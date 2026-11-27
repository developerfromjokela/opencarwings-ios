//
//  DotRoute.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 27.11.2026.
//

import Foundation
import CoreLocation
import RestAPI
import Get

struct DotPoint {
    let coordinate: CLLocationCoordinate2D
    // nil before the gps has a fix, the server then stamps the row with the upload time
    let time: Date?
}

enum DotRoute {
    private static var cache: (vin: String, fetched: Date, files: [DOTFiles], complete: Bool)?

    // gps trace for a trip, from the dot files the car uploads every few minutes while driving
    @MainActor
    static func points(_ session: SessionBindings, vin: String, from start: Date, to end: Date) async throws -> [DotPoint] {
        let files = try await list(session, vin: vin, since: start.addingTimeInterval(-3600))
            .filter { f in
                guard let ts = f.captureTs ?? f.uploadTs else { return false }
                return ts >= start.addingTimeInterval(-600) && ts <= end.addingTimeInterval(60)
            }
            .sorted { ($0.captureTs ?? $0.uploadTs ?? .distantPast) < ($1.captureTs ?? $1.uploadTs ?? .distantPast) }

        var out: [DotPoint] = []
        for file in files {
            guard let url = file.file else { continue }
            let data = try await session.authorized { client in
                try await client.data(for: Request<Data>(url: url)).value
            }
            let rows = parse(String(decoding: data, as: UTF8.self))
            let inTrip = rows.filter { p in
                guard let t = p.time else { return false }
                return t >= start.addingTimeInterval(-60) && t <= end.addingTimeInterval(60)
            }
            guard !inTrip.isEmpty else { continue }
            // rows keep the order the car recorded them in, untimed ones lead into the first fix
            out += rows.filter { p in
                guard let t = p.time else { return true }
                return t >= start.addingTimeInterval(-60) && t <= end.addingTimeInterval(60)
            }
        }
        return out
    }

    @MainActor
    private static func list(_ session: SessionBindings, vin: String, since: Date) async throws -> [DOTFiles] {
        if let c = cache, c.vin == vin, Date().timeIntervalSince(c.fetched) < 300,
           c.complete || (c.files.compactMap({ $0.uploadTs }).min() ?? .distantFuture) <= since {
            return c.files
        }
        let endpoint = Paths.api.car.vin(vin).probe.dotfiles
        let pageSize = 100
        let first = try await session.authorized { client in
            try await client.send(endpoint.get(page: 1, pageSize: pageSize)).value
        }
        var files = first.results
        let stamps = first.results.compactMap { $0.uploadTs }
        let ascending = (stamps.first ?? .distantPast) < (stamps.last ?? .distantPast)
        let pages = (first.count + pageSize - 1) / pageSize

        if ascending && pages > 1 {
            // oldest first, so walk back from the last page
            files = []
            var page = pages
            while page >= 1 && page > pages - 5 {
                let p = page
                let result = try await session.authorized { client in
                    try await client.send(endpoint.get(page: p, pageSize: pageSize)).value
                }
                files += result.results
                if let oldest = result.results.compactMap({ $0.uploadTs }).min(), oldest < since { break }
                page -= 1
            }
        } else if !ascending {
            var next = first.next
            var page = 1
            while let url = next, page < 5,
                  let oldest = files.compactMap({ $0.uploadTs }).min(), oldest >= since {
                let result = try await session.authorized { client in
                    try await client.send(endpoint.getPage(url: url)).value
                }
                files += result.results
                next = result.next
                page += 1
            }
        }
        cache = (vin, Date(), files, files.count >= first.count)
        return files
    }

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yy.MM.dd HH:mm:ss"
        return f
    }()

    static func parse(_ csv: String) -> [DotPoint] {
        var lines = csv.split(whereSeparator: \.isNewline).map(String.init)
        guard !lines.isEmpty else { return [] }
        let header = fields(lines.removeFirst())
        guard let gpsCol = header.firstIndex(of: "GPS Position") else { return [] }
        let naviCol = header.firstIndex(of: "Navi position")
        let rawTimeCol = header.firstIndex(of: "GPS time_raw")

        var out: [DotPoint] = []
        for line in lines {
            let row = fields(line)
            func value(_ i: Int?) -> String? {
                guard let i, i < row.count, !row[i].isEmpty else { return nil }
                return row[i]
            }
            guard let c = coordinate(value(gpsCol)) ?? coordinate(value(naviCol)) else { continue }
            // gps time_raw is all zeros until the receiver has a fix
            let time = value(rawTimeCol).flatMap { timeFormat.date(from: $0) }
            out.append(DotPoint(coordinate: c, time: time))
        }
        return out
    }

    private static func coordinate(_ text: String?) -> CLLocationCoordinate2D? {
        guard let parts = text?.split(separator: ","), parts.count == 2,
              let lat = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let lon = Double(parts[1].trimmingCharacters(in: .whitespaces)),
              !(lat == 0 && lon == 0) else { return nil }
        let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        return CLLocationCoordinate2DIsValid(c) ? c : nil
    }

    private static func fields(_ line: String) -> [String] {
        var out: [String] = []
        var current = ""
        var quoted = false
        for ch in line {
            if ch == "\"" {
                quoted.toggle()
            } else if ch == "," && !quoted {
                out.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        out.append(current)
        return out
    }
}
