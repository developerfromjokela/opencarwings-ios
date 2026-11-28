//
//  ServiceStatus.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 26.11.2026.
//

import Foundation

// Live state of the public uptime kuma status page set in StatusPageURL
@MainActor
final class ServiceStatus: ObservableObject {
    struct Service: Identifiable, Equatable {
        enum State { case up, down, pending, maintenance, unknown }
        let id: String
        let name: String
        let state: State
    }

    @Published private(set) var services: [Service] = []
    @Published private(set) var incident: String?
    @Published private(set) var failed = false

    static var pageURL: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "StatusPageURL") as? String,
              !value.isEmpty else { return nil }
        return URL(string: value)
    }

    private struct Page: Decodable {
        struct Incident: Decodable { let title: String?; let pin: Bool?; let active: Bool? }
        struct Group: Decodable { let monitorList: [Monitor] }
        struct Monitor: Decodable { let id: Int; let name: String }
        // Kuma 2 sends a list of incidents, older versions a single pinned one
        let incident: Incident?
        let incidents: [Incident]?
        let publicGroupList: [Group]
    }

    private struct Beats: Decodable {
        struct Beat: Decodable { let status: Int }
        let heartbeatList: [String: [Beat]]
    }

    // Kuma names the services in norwegian
    private static let english = [
        "appen og nettportalen": "App and web portal",
        "navigasjonsenheten": "Navigation unit",
        "nettsiden": "Website",
        "varsler i appen": "Notices in the app",
    ]

    func refresh() async {
        // https://host/status/<slug> -> https://host/api/status-page/<slug>
        guard let page = Self.pageURL, let slug = page.pathComponents.last,
              var root = URLComponents(url: page, resolvingAgainstBaseURL: false) else { return }
        root.path = ""
        root.query = nil
        guard let base = root.url else { return }
        do {
            async let info: Page = fetch(base.appendingPathComponent("api/status-page/\(slug)"))
            async let beats: Beats = fetch(base.appendingPathComponent("api/status-page/heartbeat/\(slug)"))
            let (p, b) = try await (info, beats)
            let norwegian = AppLanguage.current == .norwegian
            services = p.publicGroupList.flatMap(\.monitorList).map { m in
                let name = m.name.trimmingCharacters(in: .whitespaces)
                let state: Service.State
                switch b.heartbeatList[String(m.id)]?.last?.status {
                case 1: state = .up
                case 0: state = .down
                case 2: state = .pending
                case 3: state = .maintenance
                default: state = .unknown
                }
                return Service(id: String(m.id), name: norwegian ? name : (Self.english[name.lowercased()] ?? name), state: state)
            }
            let shown = (p.incidents ?? [p.incident].compactMap { $0 }).first { $0.pin != false && $0.active != false }
            incident = shown?.title?.trimmingCharacters(in: .whitespaces)
            failed = false
        } catch {
            failed = true
            print("Status page unavailable: \(error)")
        }
    }

    private func fetch<T: Decodable>(_ url: URL) async throws -> T {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
