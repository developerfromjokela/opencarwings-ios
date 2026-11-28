//
//  TripTrackViews.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import SwiftUI
import MapKit
import Charts
import RestAPI

// MARK: - Model

struct TrackSample: Identifiable {
    let id: Int
    let coordinate: CLLocationCoordinate2D?
    let time: Date?
    let usedWh: Double
    let regenWh: Double
    let totalUsedWh: Double
    let totalRegenWh: Double
    let distanceKm: Double
    let speedKmh: Double?
    let roadType: Int?
}

@MainActor
final class TripTrackModel: ObservableObject {
    @Published private(set) var samples: [TrackSample] = []
    @Published private(set) var isLoading = false
    @Published private(set) var loaded = false
    @Published private(set) var error: String? = nil
    @Published private(set) var dotPoints: [DotPoint] = []

    var coordinates: [CLLocationCoordinate2D] { samples.compactMap(\.coordinate) }
    var dotCoordinates: [CLLocationCoordinate2D] { dotPoints.map(\.coordinate) }
    // The dot trace has a point every few seconds, the energy records only every few hundred metres
    var usesDotRoute: Bool { dotPoints.count >= 2 && dotPoints.count > coordinates.count }
    var routeCoordinates: [CLLocationCoordinate2D] { usesDotRoute ? dotCoordinates : coordinates }
    var hasRoute: Bool { routeCoordinates.count >= 2 }

    func load(_ session: SessionBindings?, trip: CRMTrip) async {
        guard let session, !loaded, !isLoading, let vin = session.car.wrappedValue?.vin else { return }
        isLoading = true
        error = nil
        do {
            let records = try await ProbeLoader.track(session, vin: vin,
                                                      from: trip.startTs.addingTimeInterval(-30),
                                                      to: trip.endTs.addingTimeInterval(30))
            samples = Self.build(records)
            loaded = true
        } catch is CancellationError {
        } catch let e {
            error = e.localizedDescription
            loaded = true
        }
        do {
            dotPoints = try await DotRoute.points(session, vin: vin, from: trip.startTs, to: trip.endTs)
        } catch {
            print("DOT files unavailable: \(error)")
        }
        isLoading = false
    }

    // Some firmwares send running counters instead of per-record values
    private static func perStep(_ raw: [Double]) -> [Double] {
        guard raw.count >= 4 else { return raw }
        let increasing = zip(raw, raw.dropFirst()).allSatisfy { $1 >= $0 }
        guard increasing, (raw.last ?? 0) > (raw.first ?? 0) else { return raw }
        var out: [Double] = [0]
        for i in 1..<raw.count { out.append(raw[i] - raw[i - 1]) }
        return out
    }

    static func build(_ records: [CRMDistanceRecord]) -> [TrackSample] {
        let used = perStep(records.map { $0.consumedWh ?? 0 })
        let regen = perStep(records.map { $0.regeneratedWh ?? 0 })
        var samples: [TrackSample] = []
        var totalUsed = 0.0
        var totalRegen = 0.0
        var distance = 0.0
        var lastLocation: CLLocation? = nil
        var lastTime: Date? = nil

        for (i, r) in records.enumerated() {
            var coordinate: CLLocationCoordinate2D? = nil
            if let lat = Double(r.latitude ?? ""), let lon = Double(r.longitude ?? ""), !(lat == 0 && lon == 0) {
                let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                if CLLocationCoordinate2DIsValid(c) { coordinate = c }
            }
            var speed: Double? = nil
            if let c = coordinate {
                let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
                if let last = lastLocation {
                    let stepKm = here.distance(from: last) / 1000
                    distance += stepKm
                    if let t = r.timestamp, let lt = lastTime {
                        let hours = t.timeIntervalSince(lt) / 3600
                        if hours > 0 {
                            let v = stepKm / hours
                            if v < 200 { speed = v }
                        }
                    }
                }
                lastLocation = here
                lastTime = r.timestamp
            }
            totalUsed += used[i]
            totalRegen += regen[i]
            samples.append(TrackSample(id: i, coordinate: coordinate, time: r.timestamp,
                                       usedWh: used[i], regenWh: regen[i],
                                       totalUsedWh: totalUsed, totalRegenWh: totalRegen,
                                       distanceKm: distance, speedKmh: speed, roadType: r.roadType))
        }
        return samples
    }
}

// MARK: - Route map

struct TripRouteTab: View {
    let trip: CRMTrip
    @ObservedObject var track: TripTrackModel

    private struct Segment: Identifiable {
        let id: Int
        let coordinates: [CLLocationCoordinate2D]
        let color: Color
    }

    private enum Intensity { case regen, normal, high }

    private func color(_ i: Intensity) -> Color {
        switch i {
        case .regen: return ModernTheme.series[2]
        case .normal: return ModernTheme.series[0]
        case .high: return ModernTheme.series[1]
        }
    }

    private var segments: [Segment] {
        let s = track.samples.filter { $0.coordinate != nil }
        guard s.count >= 2 else { return [] }
        let rates: [Double] = (1..<s.count).map { i in
            let km = max(s[i].distanceKm - s[i - 1].distanceKm, 0.001)
            return (s[i].usedWh - s[i].regenWh) / km
        }
        let positive = rates.filter { $0 > 0 }.sorted()
        let median = positive.isEmpty ? 0 : positive[positive.count / 2]

        func level(_ rate: Double) -> Intensity {
            if rate < 0 { return .regen }
            if median > 0 && rate > median * 1.5 { return .high }
            return .normal
        }

        var out: [Segment] = []
        var run: [CLLocationCoordinate2D] = [s[0].coordinate!]
        var current = level(rates[0])
        for i in 1..<s.count {
            let l = level(rates[i - 1])
            if l != current {
                out.append(Segment(id: out.count, coordinates: run, color: color(current)))
                run = [run.last!]
                current = l
            }
            run.append(s[i].coordinate!)
        }
        out.append(Segment(id: out.count, coordinates: run, color: color(current)))
        return out
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if track.hasRoute {
                Map(initialPosition: .automatic) {
                    if track.usesDotRoute {
                        MapPolyline(coordinates: track.dotCoordinates)
                            .stroke(ModernTheme.series[0], style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    } else {
                        ForEach(segments) { seg in
                            MapPolyline(coordinates: seg.coordinates)
                                .stroke(seg.color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        }
                    }
                    if let first = track.routeCoordinates.first {
                        Marker("Start", systemImage: "flag.fill", coordinate: first).tint(.green)
                    }
                    if let last = track.routeCoordinates.last {
                        Marker("End", systemImage: "flag.checkered", coordinate: last).tint(.red)
                    }
                    behaviourAnnotations
                }
                .ignoresSafeArea(edges: [.horizontal, .bottom])
                if !track.usesDotRoute { legend }
            } else if track.isLoading {
                ProgressView("Loading route…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TripMapTab(trip: trip)
            }
        }
    }

    @MapContentBuilder
    private var behaviourAnnotations: some MapContent {
        ForEach(Array((trip.suddenAccelerationsList ?? []).enumerated()), id: \.offset) { _, b in
            if let c = b.coordinate {
                Annotation("Sudden Accel: \(b.formattedTime)", coordinate: c, anchor: .center) {
                    SmallPinView(color: .yellow)
                }
            }
        }
        ForEach(Array((trip.suddenStartsList ?? []).enumerated()), id: \.offset) { _, b in
            if let c = b.coordinate {
                Annotation("Sudden Start: \(b.formattedTime)", coordinate: c, anchor: .center) {
                    SmallPinView(color: .orange)
                }
            }
        }
        ForEach(Array((trip.nonEcoDecelerationsList ?? []).enumerated()), id: \.offset) { _, b in
            if let c = b.coordinate {
                Annotation("Non-Eco Decel: \(b.formattedTime)", coordinate: c, anchor: .center) {
                    SmallPinView(color: .purple)
                }
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            legendItem(.normal, "Normal")
            legendItem(.high, "High use")
            legendItem(.regen, "Regenerating")
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.bottom, 70)
    }

    private func legendItem(_ i: Intensity, _ title: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(color(i)).frame(width: 16, height: 5)
            Text(title)
        }
    }
}

// MARK: - Track profile (charts + table)

struct TripProfileSection: View {
    let trip: CRMTrip
    @ObservedObject var track: TripTrackModel
    @State private var showAllRows = false

    private struct EnergyLine: Identifiable {
        let id: String
        let x: Double
        let kind: String
        let kwh: Double
    }

    private var usedLabel: String { NSLocalizedString("Used", comment: "Energy used") }
    private var regenLabel: String { NSLocalizedString("Regenerated", comment: "") }

    private var byDistance: Bool { (track.samples.last?.distanceKm ?? 0) > 0.2 }

    private func xValue(_ s: TrackSample) -> Double {
        if byDistance { return distanceValue(s.distanceKm) }
        guard let t = s.time, let start = track.samples.first?.time else { return Double(s.id) }
        return t.timeIntervalSince(start) / 60
    }

    private var xLabel: String {
        byDistance ? distanceUnit() : NSLocalizedString("min", comment: "minutes")
    }

    private var energyLines: [EnergyLine] {
        track.samples.flatMap { s in
            [EnergyLine(id: "u\(s.id)", x: xValue(s), kind: usedLabel, kwh: s.totalUsedWh / 1000),
             EnergyLine(id: "r\(s.id)", x: xValue(s), kind: regenLabel, kwh: s.totalRegenWh / 1000)]
        }
    }

    private var speedSamples: [TrackSample] { track.samples.filter { $0.speedKmh != nil } }

    var body: some View {
        VStack(spacing: 12) {
            if track.isLoading {
                ProgressView().padding(.vertical, 30)
            } else if track.samples.isEmpty {
                Card {
                    Label {
                        Text(track.error ?? NSLocalizedString("The car did not upload GPS track points for this trip.", comment: ""))
                    } icon: {
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            } else {
                summary
                energyChart
                stepChart
                if speedSamples.count >= 3 { speedChart }
                table
            }
        }
    }

    private var summary: some View {
        let last = track.samples.last
        let speeds = speedSamples.compactMap(\.speedKmh)
        return Card {
            InfoGrid {
                InfoCell("Track points", "\(track.samples.count)", icon: "point.3.connected.trianglepath.dotted")
                InfoCell("GPS distance", fmtDistance(last?.distanceKm, digits: 1), icon: "ruler")
                InfoCell("Energy used", fmt((last?.totalUsedWh ?? 0) / 1000, "kWh", digits: 2), icon: "bolt")
                InfoCell("Regenerated", fmt((last?.totalRegenWh ?? 0) / 1000, "kWh", digits: 2), icon: "leaf")
                InfoCell("Peak speed (GPS)", formatSpeed(speeds.max(), digits: 0), icon: "speedometer")
                InfoCell("Recorded", timeRange, icon: "clock")
            }
        }
    }

    private var timeRange: String {
        guard let a = track.samples.first?.time, let b = track.samples.last?.time else { return "–" }
        return "\(a.formatted(date: .omitted, time: .shortened)) – \(b.formatted(date: .omitted, time: .shortened))"
    }

    private var energyChart: some View {
        Card("Energy over the trip") {
            Chart(energyLines) { p in
                LineMark(x: .value(xLabel, p.x), y: .value("kWh", p.kwh))
                    .foregroundStyle(by: .value("Type", p.kind))
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartForegroundStyleScale(domain: [usedLabel, regenLabel], range: [ModernTheme.series[0], ModernTheme.series[2]])
            .chartLegend(position: .top, alignment: .leading)
            .chartXAxisLabel(xLabel, alignment: .trailing)
            .chartYAxisLabel("kWh", position: .leading)
            .frame(height: 200)
        }
    }

    private var stepChart: some View {
        Card("Energy per track point") {
            VStack(alignment: .leading, spacing: 8) {
                Chart(track.samples) { s in
                    BarMark(x: .value(xLabel, xValue(s)), y: .value("Wh", s.usedWh))
                        .foregroundStyle(ModernTheme.series[0])
                    BarMark(x: .value(xLabel, xValue(s)), y: .value("Wh", -s.regenWh))
                        .foregroundStyle(ModernTheme.series[2])
                }
                .chartXAxisLabel(xLabel, alignment: .trailing)
                .chartYAxisLabel("Wh", position: .leading)
                .frame(height: 170)
                HStack(spacing: 16) {
                    legendDot(ModernTheme.series[0], "Used (up)")
                    legendDot(ModernTheme.series[2], "Regenerated (down)")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func legendDot(_ color: Color, _ title: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(title)
        }
    }

    private var speedChart: some View {
        Card("Speed (from GPS)") {
            Chart(speedSamples) { s in
                AreaMark(x: .value(xLabel, xValue(s)), y: .value("Speed", speedValue(s.speedKmh ?? 0)))
                    .foregroundStyle(ModernTheme.series[0].opacity(0.2))
                    .interpolationMethod(.monotone)
                LineMark(x: .value(xLabel, xValue(s)), y: .value("Speed", speedValue(s.speedKmh ?? 0)))
                    .foregroundStyle(ModernTheme.series[0])
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.monotone)
            }
            .chartXAxisLabel(xLabel, alignment: .trailing)
            .chartYAxisLabel(usingMile() ? "mph" : "km/h", position: .leading)
            .frame(height: 170)
        }
    }

    private func speedValue(_ kmh: Double) -> Double { usingMile() ? kmh * 0.621371 : kmh }

    private var table: some View {
        let rows = showAllRows ? track.samples : Array(track.samples.prefix(25))
        return Card("Track points") {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text("Time").frame(maxWidth: .infinity, alignment: .leading)
                    Text(distanceUnit()).frame(width: 50, alignment: .trailing)
                    Text("Wh +").frame(width: 50, alignment: .trailing)
                    Text("Wh −").frame(width: 50, alignment: .trailing)
                    Text(usingMile() ? "mph" : "km/h").frame(width: 46, alignment: .trailing)
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 6)
                ForEach(rows) { s in
                    Divider()
                    HStack(spacing: 6) {
                        Text(s.time?.formatted(date: .omitted, time: .standard) ?? "–")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(fmt(distanceValue(s.distanceKm), digits: 2)).frame(width: 50, alignment: .trailing)
                        Text(fmt(s.usedWh, digits: 0)).frame(width: 50, alignment: .trailing)
                        Text(fmt(s.regenWh, digits: 0)).frame(width: 50, alignment: .trailing)
                        Text(s.speedKmh.map { fmt(speedValue($0), digits: 0) } ?? "–").frame(width: 46, alignment: .trailing)
                    }
                    .font(.caption.monospacedDigit())
                    .padding(.vertical, 6)
                }
                if track.samples.count > 25 {
                    Button(showAllRows
                           ? NSLocalizedString("Show fewer", comment: "")
                           : String(format: NSLocalizedString("Show all %d points", comment: ""), track.samples.count)) {
                        withAnimation { showAllRows.toggle() }
                    }
                    .font(.footnote)
                    .padding(.top, 10)
                }
            }
        }
    }
}
