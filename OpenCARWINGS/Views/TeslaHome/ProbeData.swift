//
//  ProbeData.swift
//  OpenCARWINGS
//
//  Loading and aggregating CARWINGS probe data (trips, charging sessions,
//  GPS track points) for the Insights, Service and trip detail screens.
//

import Foundation
import SwiftUI
import RestAPI
import Get

// MARK: - Loading

enum ProbeLoader {
    /// Trips newest first, following pagination until `since` is passed or
    /// `maxPages` pages have been read. `complete` is false when pages were left.
    @MainActor
    static func trips(_ session: SessionBindings, vin: String, since: Date?, maxPages: Int = 10) async throws -> (trips: [CRMTrip], complete: Bool) {
        let endpoint = Paths.api.car.vin(vin).probe.trips
        var all: [CRMTrip] = []
        var next: URL? = nil
        for _ in 0..<maxPages {
            let current = next
            let page = try await session.authorized { client in
                try await client.send(current.map { endpoint.getPage(url: $0) } ?? endpoint.get(page: nil, pageSize: 100)).value
            }
            all += page.results
            next = page.next
            if next == nil { break }
            if let since, let oldest = page.results.map(\.startTs).min(), oldest < since { break }
        }
        var complete = next == nil
        if let since {
            if all.contains(where: { $0.startTs < since }) { complete = true }
            all = all.filter { $0.startTs >= since }
        }
        return (all.sorted { $0.startTs > $1.startTs }, complete)
    }

    @MainActor
    static func chargeSessions(_ session: SessionBindings, vin: String, since: Date?, maxPages: Int = 5) async throws -> [CRMChargeHistory] {
        let endpoint = Paths.api.car.vin(vin).probe.chargingHistory
        var all: [CRMChargeHistory] = []
        var next: URL? = nil
        for _ in 0..<maxPages {
            let current = next
            let page = try await session.authorized { client in
                try await client.send(current.map { endpoint.getPage(url: $0) } ?? endpoint.get(page: nil, pageSize: 100)).value
            }
            all += page.results
            next = page.next
            if next == nil { break }
            if let since, let oldest = page.results.map(\.startTime).min(), oldest < since { break }
        }
        if let since { all = all.filter { $0.startTime >= since } }
        return all.sorted { $0.startTime > $1.startTime }
    }

    /// GPS track points recorded between two instants.
    @MainActor
    static func track(_ session: SessionBindings, vin: String, from start: Date, to end: Date) async throws -> [CRMDistanceRecord] {
        let formatter = ISO8601DateFormatter()
        let s = formatter.string(from: start)
        let e = formatter.string(from: end)
        let records = try await session.authorized { client in
            try await client.send(Paths.api.probe.location.vin(vin).get(start: s, end: e)).value
        }
        return records.sorted { ($0.timestamp ?? .distantPast) < ($1.timestamp ?? .distantPast) }
    }
}

// MARK: - Units

/// Distance in the user's unit (km or mi) for chart values.
func distanceValue(_ km: Double) -> Double { usingMile() ? km / 1.609344 : km }
func distanceUnit() -> String { usingMile() ? "mi" : "km" }
func efficiencyValue(_ whPerKm: Double) -> Double { usingMile() ? whPerKm * 1.609344 : whPerKm }

// MARK: - Trip helpers

extension CRMTrip {
    /// Energy taken from the pack, from Wh counters or GIDs as a fallback.
    var usedKWh: Double? {
        if let s = whEnergyStart, let e = whEnergyEnd, s > 0, e > 0 { return max(0, (s - e) / 1000) }
        if let s = bdaEnergyContentStart, let e = bdaEnergyContentEnd, s > 0, e > 0 { return max(0, Double(s - e) * 80 / 1000) }
        return nil
    }

    var durationSeconds: Int {
        if let t = tripTime, t > 0 { return t }
        return max(0, Int(endTs.timeIntervalSince(startTs)))
    }

    var usedWhPerKm: Double? {
        guard let kwh = usedKWh, let d = distance, d > 0.5 else { return nil }
        return kwh * 1000 / d
    }

    /// Mean outside temperature, ignoring sensor sentinel values.
    var outsideTemp: Double? {
        let valid = [outsideTempStart, outsideTempEnd].compactMap { $0 }.filter { $0 > -40 && $0 < 60 }
        guard !valid.isEmpty else { return nil }
        return valid.reduce(0, +) / Double(valid.count)
    }
}

extension CRMChargeHistory {
    var isQuick: Bool { chargingType == 3 }

    var addedKWh: Double? {
        guard let a = gidsStart, let b = gidsEnd, b > a else { return nil }
        return Double(b - a) * 80 / 1000
    }

    var minutes: Int { max(0, Int(endTime.timeIntervalSince(startTime) / 60)) }
}

struct TripTotals {
    var count = 0
    var km = 0.0
    var kwh = 0.0
    var regenKWh = 0.0
    var seconds = 0
    var kmWithEnergy = 0.0

    init(_ trips: [CRMTrip] = []) { trips.forEach { add($0) } }

    mutating func add(_ t: CRMTrip) {
        count += 1
        let d = t.distance ?? 0
        km += d
        seconds += t.durationSeconds
        regenKWh += (t.regen ?? 0) / 1000
        if let used = t.usedKWh {
            kwh += used
            kmWithEnergy += d
        }
    }

    /// Only trips that reported energy count towards efficiency.
    var whPerKm: Double? { kmWithEnergy > 1 ? kwh * 1000 / kmWithEnergy : nil }
}

// MARK: - Shared chart pieces

/// Coloured dot + name + value, for legends and breakdown lists.
struct LegendRow: View {
    var color: Color
    var title: LocalizedStringKey
    var value: String

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(title).font(.subheadline)
            Spacer(minLength: 8)
            Text(value).font(.subheadline.monospacedDigit()).foregroundStyle(TeslaTheme.secondary)
        }
    }
}

/// Horizontal share bar split into coloured parts with 2px gaps.
struct ShareBar: View {
    struct Part: Identifiable {
        let id: String
        let value: Double
        let color: Color
    }
    var parts: [Part]

    var body: some View {
        let total = max(parts.reduce(0) { $0 + $1.value }, 0.0001)
        GeometryReader { geo in
            let gaps = CGFloat(max(parts.count - 1, 0)) * 2
            HStack(spacing: 2) {
                ForEach(parts) { p in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(p.color)
                        .frame(width: max(0, (geo.size.width - gaps) * CGFloat(p.value / total)))
                }
            }
        }
        .frame(height: 14)
    }
}
