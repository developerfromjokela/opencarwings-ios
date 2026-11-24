//
//  NoticeCenter.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 24.11.2026.
//

import Foundation
import KeychainAccess

struct ServiceNotice: Identifiable, Equatable, Decodable {
    enum Kind: String, Decodable {
        case info, maintenance, outage
    }

    struct Localized: Equatable, Decodable {
        let nb: String
        let en: String
    }

    struct Window: Equatable, Decodable {
        let start: String?
        let end: String?
    }

    let id: String
    let kind: Kind
    let title: Localized
    let body: Localized
    let window: Window?

    var localizedTitle: String { ServiceNotice.prefersNorwegian ? title.nb : title.en }
    var localizedBody: String { ServiceNotice.prefersNorwegian ? body.nb : body.en }
    var windowStart: Date? { window?.start.flatMap(ServiceNotice.parseDate) }
    var windowEnd: Date? { window?.end.flatMap(ServiceNotice.parseDate) }

    static var prefersNorwegian: Bool {
        let code = Locale.preferredLanguages.first.map { Locale(identifier: $0).language.languageCode?.identifier ?? "" } ?? ""
        return ["nb", "no", "nn"].contains(code)
    }

    private static func parseDate(_ value: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: value) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: value)
    }
}

/// Fetches maintenance and service notices for the signed-in server and keeps track of
/// which ones this install has confirmed. The service only ever sees a random install id.
@MainActor
final class NoticeCenter: ObservableObject {
    @Published private(set) var current: ServiceNotice?

    private var queue: [ServiceNotice] = []
    private var refreshing = false
    private let defaults = UserDefaults.standard

    private static let ackedKey = "notice_acked"
    private static let pendingKey = "notice_pending_acks"
    private static let deviceKey = "notice_device"

    private var baseURL: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "NoticeServiceURL") as? String,
              !value.isEmpty else { return nil }
        return URL(string: value)
    }

    private var deviceId: String {
        if let id = defaults.string(forKey: Self.deviceKey) { return id }
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: Self.deviceKey)
        return id
    }

    private var serverHost: String? {
        guard let server = try? KeychainConfig.keychain().get("ocw_server"), !server.isEmpty else { return nil }
        let withScheme = server.contains("://") ? server : "https://\(server)"
        return URLComponents(string: withScheme)?.host?.lowercased()
    }

    private var acked: [String] {
        get { defaults.stringArray(forKey: Self.ackedKey) ?? [] }
        set { defaults.set(Array(newValue.suffix(200)), forKey: Self.ackedKey) }
    }

    private var pending: [String: String] {
        get { defaults.dictionary(forKey: Self.pendingKey) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Self.pendingKey) }
    }

    func refresh() async {
        guard !refreshing, let baseURL, let host = serverHost else { return }
        refreshing = true
        defer { refreshing = false }

        await sendPendingAcks()

        var components = URLComponents(url: baseURL.appendingPathComponent("v1/notices"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "server", value: host),
            URLQueryItem(name: "device", value: deviceId),
        ]
        guard let url = components?.url else { return }

        do {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let notices = try JSONDecoder().decode([ServiceNotice].self, from: data)
            let done = Set(acked)
            queue = notices.filter { !done.contains($0.id) }
            if let current, !queue.contains(current) {
                self.current = nil
            }
            if self.current == nil {
                self.current = queue.first
            }
        } catch {
            print("Notices unavailable: \(error)")
        }
    }

    func confirm(_ notice: ServiceNotice) {
        acked.append(notice.id)
        queue.removeAll { $0.id == notice.id }
        current = queue.first

        guard let host = serverHost else { return }
        var p = pending
        p[notice.id] = host
        pending = p
        Task { await sendPendingAcks() }
    }

    private func sendPendingAcks() async {
        guard let baseURL else { return }
        for (id, host) in pending {
            var request = URLRequest(url: baseURL.appendingPathComponent("v1/notices/\(id)/ack"), timeoutInterval: 10)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(["server": host, "device": deviceId])
            guard let result = try? await URLSession.shared.data(for: request),
                  let status = (result.1 as? HTTPURLResponse)?.statusCode else { continue }
            // 404 means the notice has ended or was withdrawn, so there is nothing left to confirm.
            if status == 204 || status == 404 {
                var p = pending
                p.removeValue(forKey: id)
                pending = p
            }
        }
    }
}
