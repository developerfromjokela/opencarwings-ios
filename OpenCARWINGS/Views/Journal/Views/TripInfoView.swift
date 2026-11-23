//
//  TripInfoView.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 26.10.2026.
//

import SwiftUI
import RestAPI
import MapKit
import Charts

struct TripInfoView: View {
    let trip: CRMTrip
    @Binding var car: Car?
    /// When set, the GPS track for the trip is loaded from the server.
    var session: SessionBindings? = nil

    @StateObject private var track = TripTrackModel()
 
    var body: some View {
        VStack(spacing: 0) {
            TabView {
                page { InfoTab(trip: trip) }
                    .tabItem { Label("Info", systemImage: "info.circle") }
 
                if session != nil {
                    TripRouteTab(trip: trip, track: track)
                        .tabItem { Label("Route", systemImage: "map") }
                } else if trip.hasLocation {
                    TripMapTab(trip: trip)
                        .tabItem { Label("Map", systemImage: "map") }
                }
 
                if car?.tcuType != .continental2012 {
                    TirePressureTab(trip: trip, car: $car)
                        .tabItem { Label("TPMS", systemImage: "tirepressure") }
                }
 
                page {
                    VStack(spacing: 12) {
                        EnergyTab(trip: trip)
                        if session != nil {
                            TripProfileSection(trip: trip, track: track)
                        }
                    }
                }
                    .tabItem { Label("Energy", systemImage: "bolt") }
 
                page { BatteryTab(trip: trip) }
                    .tabItem { Label("Battery", systemImage: "battery.100") }
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(Text(trip.startTs.formatted(date: .abbreviated, time: .standard)))
        .task { await track.load(session, trip: trip) }
    }
 
    private func page<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ScrollView { content().padding() }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }
}
 
// MARK: - Info
 
struct InfoTab: View {
    let trip: CRMTrip
    private let cols = [GridItem(.flexible()), GridItem(.flexible())]

    private var regenShare: String {
        guard let regen = trip.regen, let used = trip.usedKWh, used > 0 else { return "–" }
        return fmtPercent(regen / 1000 / (used + regen / 1000) * 100)
    }

    private var highwayShare: String {
        guard let hw = trip.highwayDrivingTime, trip.durationSeconds > 0 else { return "–" }
        return fmtPercent(Double(hw) / Double(trip.durationSeconds) * 100)
    }
 
    var body: some View {
        VStack(spacing: 12) {
            // Summary tiles (shown above the tabs on web)
            LazyVGrid(columns: cols, spacing: 12) {
                SummaryTile("Driven Distance", formatDistance(Measurement(value: trip.distance ?? 0, unit: UnitLength.kilometers)), icon: "base.unit")
                if trip.averageSpeed ?? 0 > 0 {
                    SummaryTile("Average speed", formatSpeed(trip.averageSpeed), icon: "speedometer")
                }
                SummaryTile("Energy consumed", fmt(trip.consumedKWh, "kWh", digits: 2), icon: "bolt.circle")
                if trip.ecoTreeCount ?? 0 > 0 {
                    EcoTreeTile(value: trip.ecoTreeCount)
                }
                SummaryTile("Duration", fmtHHMM(trip.tripTime), icon: "clock")
                SummaryTile("Regenerated", fmt(trip.regen.map { $0 / 1000 }, "kWh", digits: 1), icon: "leaf")
                SummaryTile("Avg. consumption", formatEfficiency(trip.whPerKm), icon: "bolt")
            }
 
            Card {
                InfoGrid {
                    InfoCell("Trip end date", trip.endTs.formatted(date: .abbreviated, time: .shortened), icon: "flag.checkered")
                    InfoCell("Max speed", formatSpeed(trip.maxSpeed), icon: "speedometer")
                    InfoCell("Outside temp at start", fmtTemp(trip.outsideTempStart), icon: "thermometer.medium")
                    InfoCell("Outside temp at finish", fmtTemp(trip.outsideTempEnd), icon: "thermometer.medium")
                    InfoCell("Cabin preconditioning", trip.isUsedPreheating.map { $0 ? "Yes" : "No" } ?? "–", icon: "windshield.rear.and.heat.waves")
                    InfoCell("Highway driving time", fmtHHMM(trip.highwayDrivingTime), icon: "road.lanes")
                    InfoCell("Optimal highway time", fmtHHMM(trip.highwayOptimalSpeedTime), icon: "road.lanes")
                    InfoCell("A/C usage", fmtHHMM(trip.airconUsage), icon: "fan")
                    InfoCell("Idling time", fmtHHMM(trip.idlingTime), icon: "pause.circle")
                    InfoCell("Headlights usage time", fmtHHMM(trip.headlightOnTime), icon: "sun.max")
                    InfoCell("Sudden accelerations", fmt(trip.suddenAccelerations), icon: "arrow.up.right.circle")
                    InfoCell("Sudden decelerations", fmt(trip.suddenDecelerations), icon: "arrow.down.circle")
                    InfoCell("Odometer at start", fmtOdometer(trip.startOdometer), icon: "gauge")
                    InfoCell("Average acceleration", fmt(trip.averageAcceleration, "G", digits: 2), icon: "gyroscope")
                    InfoCell("Moving time", fmtHHMM(max(0, trip.durationSeconds - (trip.idlingTime ?? 0))), icon: "car")
                    InfoCell("Recovered by regen", regenShare, icon: "arrow.triangle.2.circlepath")
                    InfoCell("Highway share", highwayShare, icon: "road.lanes.curved.right")
                    InfoCell("Odometer at end", fmtOdometer(trip.startOdometer.map { $0 + Int((trip.distance ?? 0).rounded()) }), icon: "gauge.with.needle")
                }
            }
        }
    }
}
 
struct TripMapTab: View {
    let trip: CRMTrip

    var body: some View {
        if let start = trip.startCoordinate, let end = trip.endCoordinate {
            Map(initialPosition: .automatic) {
                MapPolyline(coordinates: [start, end])
                    .stroke(.blue, lineWidth: 4)

                Marker("Start", systemImage: "flag.fill", coordinate: start)
                    .tint(.green)
                Marker("End", systemImage: "flag.checkered", coordinate: end)
                    .tint(.red)
 
                if let suddenStarts = trip.suddenStartsList {
                    ForEach(Array(suddenStarts.enumerated()), id: \.offset) { _, behavior in
                        if let coordinate = behavior.coordinate {
                            Annotation("Sudden Start: \(behavior.formattedTime)", coordinate: coordinate, anchor: .center) {
                                SmallPinView(color: .orange)
                            }
                        }
                    }
                }

                if let suddenAccels = trip.suddenAccelerationsList {
                    ForEach(Array(suddenAccels.enumerated()), id: \.offset) { _, behavior in
                        if let coordinate = behavior.coordinate {
                            Annotation("Sudden Accel: \(behavior.formattedTime)", coordinate: coordinate, anchor: .center) {
                                SmallPinView(color: .yellow)
                            }
                        }
                    }
                }

                if let nonEcoDecels = trip.nonEcoDecelerationsList {
                    ForEach(Array(nonEcoDecels.enumerated()), id: \.offset) { _, behavior in
                        if let coordinate = behavior.coordinate {
                            Annotation("Non-Eco Decel: \(behavior.formattedTime)", coordinate: coordinate, anchor: .center) {
                                SmallPinView(color: .purple)
                            }
                        }
                    }
                }

                if let nonConstant = trip.nonConstantSpeeds {
                    ForEach(Array(nonConstant.enumerated()), id: \.offset) { _, behavior in
                        if let coordinate = behavior.coordinate {
                            Annotation("Non-Constant Speed: \(behavior.formattedTime)", coordinate: coordinate, anchor: .center) {
                                SmallPinView(color: .cyan)
                            }
                        }
                    }
                }
            }
            .ignoresSafeArea(edges: [.horizontal, .bottom])
        } else {
            ContentUnavailableView("Map Unavailable", systemImage: "map.slash", description: Text("Missing start or end coordinates."))
        }
    }
}

struct SmallPinView: View {
    let color: Color

    var body: some View {
        Image(systemName: "mappin.and.ellipse")
            .font(.system(size: 26))
            .foregroundColor(color)
            .shadow(radius: 2)
    }
}

extension CRMBehaviorMap {
    var coordinate: CLLocationCoordinate2D? {
        guard let lat = latitude, let lon = longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var formattedTime: String {
        guard let timestamp = timestamp else { return "Unknown Time" }
        let formatter = DateFormatter()
        formatter.timeStyle = .medium
        formatter.dateStyle = .none
        return formatter.string(from: timestamp)
    }
}
 
// MARK: - Tire Pressure Tab
 
private struct TirePressureTab: View {
    let trip: CRMTrip
    @Binding var car: Car?
 
    private func kpa(_ psi: Int?) -> Double {
        Double(psi ?? 0) * 6.89476
    }
 
    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ZStack {
                    Image("o_"+(car?.color?.rawValue ?? "l_vividblue"))
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width * 0.50)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
 
                    pressureLabel(kpa(trip.tpmsFl), alignment: .topLeading, geo: geo)
                    pressureLabel(kpa(trip.tpmsFr), alignment: .topTrailing, geo: geo)
                    pressureLabel(kpa(trip.tpmsRl), alignment: .bottomLeading, geo: geo)
                    pressureLabel(kpa(trip.tpmsRr), alignment: .bottomTrailing, geo: geo)
                }
            }
            .padding(12)
        }
    }
 
    private func pressureLabel(_ value: Double, alignment: Alignment, geo: GeometryProxy) -> some View {
        Text(convertTirePressure(valueKpa: value))
            .font(.system(size: 22, weight: .semibold))
            .frame(
                maxWidth: .infinity, maxHeight: .infinity,
                alignment: alignment
            )
            .padding(alignment == .topLeading || alignment == .bottomLeading ? .leading : .trailing, 8)
            .padding(alignment == .topLeading || alignment == .topTrailing ? .top : .bottom, 8)
    }
}
 
// MARK: - Energy
 
struct EnergyTab: View {
    let trip: CRMTrip
 
    private struct Slice: Identifiable {
        let name: String
        let value: Double
        let color: Color
        var id: String { name }
    }
 
    private var slices: [Slice] {
        [
            Slice(name: "Motor", value: trip.motorConsumption ?? 0, color: .blue),
            Slice(name: "A/C", value: trip.airconConsumption ?? 0, color: .teal),
            Slice(name: "Auxiliary", value: trip.auxiliaryConsumption ?? 0, color: .orange),
            Slice(name: "Idle", value: trip.idleConsumption ?? 0, color: .gray),
        ].filter { $0.value > 0 }
    }
 
    private var total: Double { slices.reduce(0) { $0 + $1.value } }
 
    private var efficiencyValue: Double? {
        trip.whPerKm.map { usingMile() ? $0 * 1.609344 : $0 }
    }
 
    var body: some View {
        VStack(spacing: 12) {
            hero
            if !slices.isEmpty { breakdown }
            regeneration
            events
        }
    }
 
    // MARK: Hero
 
    private var hero: some View {
        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Energy used")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(fmt(trip.consumedKWh, digits: 2))
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                        Text("kWh").font(.title3).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Efficiency")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(fmt(efficiencyValue, digits: 1))
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                    Text(efficiencyUnit()).font(.caption).foregroundStyle(.secondary)
                }
            }
 
            EnergyBar(start: trip.startKWh, end: trip.endKWh)
        }
    }
 
    // MARK: Breakdown
 
    private var breakdown: some View {
        Card("Energy Consumers") {
            HStack(spacing: 20) {
                Chart(slices) { slice in
                    SectorMark(
                        angle: .value("Energy", slice.value),
                        innerRadius: .ratio(0.62),
                        angularInset: 2
                    )
                    .cornerRadius(4)
                    .foregroundStyle(slice.color)
                }
                .frame(width: 130, height: 130)
 
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(slices) { slice in
                        HStack(spacing: 8) {
                            Circle().fill(slice.color).frame(width: 9, height: 9)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(slice.name).font(.subheadline.weight(.medium))
                                Text("\(fmt(slice.value / 1000, "kWh", digits: 2)) · \(Int((slice.value / total * 100).rounded()))%")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
 
    // MARK: Regeneration
 
    private var regeneration: some View {
        Card {
            HStack(spacing: 14) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.green)
                    .frame(width: 44, height: 44)
                    .background(Color.green.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Regenerated")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(fmt(trip.regen.map { $0 / 1000 }, "kWh", digits: 2))
                        .font(.title2.weight(.bold).monospacedDigit())
                }
                Spacer()
            }
        }
    }
 
    // MARK: Driving events
 
    private var events: some View {
        Card("Driving events") {
            EventRow(icon: "figure.run", color: .orange, title: "Sudden starts",
                     wh: trip.suddenStartConsumption, time: trip.suddenStartTime)
            Divider()
            EventRow(icon: "arrow.up.right.circle", color: .red, title: "Sudden acceleration",
                     wh: trip.suddenAccelerationConsumption, time: trip.suddenAccelerationTime)
            Divider()
            EventRow(icon: "arrow.down.circle", color: .purple, title: "Non-eco deceleration",
                     wh: trip.nonEcoDecelerationConsumption, time: trip.nonEcoDecelerationTime)
        }
    }
}
 
/// Green = energy left, orange = energy used during the trip
private struct EnergyBar: View {
    let start: Double?
    let end: Double?
 
    var body: some View {
        if let start, let end, start > 0 {
            let remaining = max(0, min(end / start, 1))
            VStack(spacing: 6) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.orange)
                        Capsule().fill(Color.green)
                            .frame(width: geo.size.width * remaining)
                    }
                }
                .frame(height: 12)
 
                HStack {
                    Text("Start \(fmt(start, "kWh", digits: 2))")
                    Spacer()
                    Text("End \(fmt(end, "kWh", digits: 2))")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }
}
 
private struct EventRow: View {
    let icon: String
    let color: Color
    let title: String
    let wh: Double?
    let time: Int?
 
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.subheadline.weight(.medium))
                Text("Time: \(fmt(time))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(fmt(wh.map { $0 / 1000 }, "kWh", digits: 2))
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }
}
 
// MARK: - HV battery

struct BatteryTab: View {
    let trip: CRMTrip

    private var sohNow: Int? { trip.sohEnd ?? trip.sohStart }

    var body: some View {
        VStack(spacing: 12) {
            hero
            comparison
            advanced
        }
    }

    // MARK: Hero

    private var hero: some View {
        Card {
            HStack(spacing: 20) {
                if let soh = sohNow {
                    VStack {
                        Text("State of health").padding(.vertical, 5)
                        Gauge(value: Double(soh), in: 0...100) {
                            Text("State of health")
                        } currentValueLabel: {
                            Text("\(soh)%").font(.title3.weight(.bold).monospacedDigit())
                        }
                        .gaugeStyle(.accessoryCircularCapacity)
                        .tint(sohColor(soh))
                        .scaleEffect(1.5)
                        .frame(width: 80, height: 80)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    if let bars = trip.bda2CapacityBarsEnd {
                        heroStat("Capacity bars", "\(bars)/12", icon: "chart.bar")
                    }
                    heroStat("Pack resistance (Hx)", fmtPercent(trip.bdaResistanceEnd), icon: "batteryblock.stack")
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func heroStat(_ title: String, _ value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }
    }

    private func sohColor(_ soh: Int) -> Color {
        switch soh {
        case 80...: return .green
        case 70..<80: return .orange
        default: return .red
        }
    }

    // MARK: Start -> End

    private var comparison: some View {
        Card("Start → End") {
            VStack(spacing: 10) {
                CompareRow("Energy (kWh)", fmt(trip.startKWh, digits: 2), fmt(trip.endKWh, digits: 2),
                           icon: "battery.75", delta: trip.consumedKWh.map { -$0 }, deltaUnit: "kWh")
                Divider()
                CompareRow("Energy (GID)", fmt(trip.bdaEnergyContentStart), fmt(trip.bdaEnergyContentEnd),
                           icon: "battery.50")
                Divider()
                CompareRow("Pack temp", tempBars(trip.battTempStart), tempBars(trip.battTempEnd),
                           icon: "thermometer.medium")
                Divider()
                CompareRow("SOH", fmtPercent(trip.sohStart), fmtPercent(trip.sohEnd),
                           icon: "heart.text.square")
                Divider()
                CompareRow("Avg cell temp", fmtTemp(trip.bdaAvgTempStart, limit: true),
                           fmtTemp(trip.bdaAvgTempEnd, limit: true), icon: "thermometer.variable")
                Divider()
                CompareRow("Max cell temp", fmtTemp(trip.bdaMaxTempStart, limit: true),
                           fmtTemp(trip.bdaMaxTempEnd, limit: true), icon: "thermometer.high")
                Divider()
                CompareRow("Min cell temp", fmtTemp(trip.bdaMinTempStart, limit: true),
                           fmtTemp(trip.bdaMinTempEnd, limit: true), icon: "thermometer.low")
            }
        }
    }

    private func tempBars(_ v: Int?) -> String { v.map { "\($0)/12" } ?? "–" }

    private func voltStat(_ title: LocalizedStringKey, _ v: Double?) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(fmt(v, "V", digits: 3)).font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }

    // MARK: Advanced

    private var advanced: some View {
        Card {
            DisclosureGroup("Advanced diagnostics") {
                VStack(spacing: 8) {
                    InfoGrid {
                        InfoCell("AC charges", fmt(trip.bdaNumberAcCharges), icon: "ev.plug.ac.type.2")
                        InfoCell("QC charges", fmt(trip.bdaNumberQcCharges), icon: "bolt.car")
                        InfoCell("SOH", fmtPercent(trip.bdaSocEnd), icon: "percent")
                        InfoCell("Accumulated current", fmt(trip.bdaRegenEnd, digits: 2), icon: "waveform.path")
                        InfoCell("SOH (new analysis)", fmtPercent(trip.bda2SocEnd), icon: "checkmark.shield")
                    }
                    HStack {
                        voltStat("Min", trip.bdaMinCellVoltStart)
                        Spacer()
                        voltStat("Avg", trip.bdaAvgCellVoltStart)
                        Spacer()
                        voltStat("Max", trip.bdaMaxCellVoltStart)
                    }
                }
                .padding(.top, 8)
                Text("SOH (new analysis) comes from the new battery degradation analysis program (AZE0).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
        }
    }
}

private struct CompareRow: View {
    let title: LocalizedStringKey
    let start: String
    let end: String
    let icon: String
    var delta: Double? = nil
    var deltaUnit: String = ""

    init(_ title: LocalizedStringKey, _ start: String, _ end: String, icon: String,
         delta: Double? = nil, deltaUnit: String = "") {
        self.title = title; self.start = start; self.end = end
        self.icon = icon; self.delta = delta; self.deltaUnit = deltaUnit
    }

    var body: some View {
        HStack {
            Label(title, systemImage: icon)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                HStack(spacing: 6) {
                    Text(start)
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                    Text(end)
                }
                .font(.subheadline.weight(.semibold).monospacedDigit())

                if let delta {
                    Text("\(delta >= 0 ? "+" : "")\(fmt(delta, deltaUnit, digits: 2))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(delta >= 0 ? .green : .orange)
                }
            }
        }
    }
}
 
// MARK: - Reusable pieces
 
struct Card<Content: View>: View {
    let title: LocalizedStringKey?
    let content: Content
 
    init(_ title: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
 
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                Text(title).font(.headline)
            }
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
 
/// Two-column grid of label/value cells.
struct InfoGrid<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
 
    var body: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), alignment: .topLeading),
                      GridItem(.flexible(), alignment: .topLeading)],
            alignment: .leading,
            spacing: 14
        ) {
            content
        }
    }
}
 
struct InfoCell: View {
    let title: LocalizedStringKey
    let value: String
    let icon: String
 
    init(_ title: LocalizedStringKey, _ value: String, icon: String) {
        self.title = title
        self.value = value
        self.icon = icon
    }
 
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
 
struct SummaryTile: View {
    let title: LocalizedStringKey
    let value: String
    let icon: String
 
    init(_ title: LocalizedStringKey, _ value: String, icon: String) {
        self.title = title
        self.value = value
        self.icon = icon
    }
 
    var body: some View {
        VStack(spacing: 4) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}
 
 
// MARK: - CRMTrip helpers
 
extension CRMTrip {
    /// Battery energy content at trip start / end, from the Wh fields.
    var startKWh: Double? { whEnergyStart.map { $0 / 1000 } }
    var endKWh: Double? { whEnergyEnd.map { $0 / 1000 } }
 
    /// Net energy used during the trip (negative if the battery gained energy).
    var consumedKWh: Double? {
        guard let s = startKWh, let e = endKWh else { return nil }
        return s - e
    }
 
    var whPerKm: Double? {
        guard let kwh = consumedKWh, let d = distance, d > 0.5 else { return nil }
        return kwh * 1000 / d
    }
 
    var startCoordinate: CLLocationCoordinate2D? { coordinate(startLatitude, startLongitude) }
    var endCoordinate: CLLocationCoordinate2D? { coordinate(endLatitude, endLongitude) }
    var hasLocation: Bool {
        (startCoordinate != nil && endCoordinate != nil) || suddenStartsList?.isEmpty == false || suddenAccelerationsList?.isEmpty == false || nonEcoDecelerationsList?.isEmpty == false || nonConstantSpeeds?.isEmpty == false
    }
    
 
    private func coordinate(_ lat: Double?, _ lon: Double?) -> CLLocationCoordinate2D? {
        guard let lat, let lon, !(lat == 0 && lon == 0) else { return nil }
        let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        return CLLocationCoordinate2DIsValid(c) ? c : nil
    }
}
