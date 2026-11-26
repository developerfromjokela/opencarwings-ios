//
//  TeslaInsightsView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import SwiftUI
import Charts
import RestAPI
import Get

struct TeslaInsightsView: View {
    @Binding var token: String
    @Binding var refreshToken: String
    @Binding var serverUrl: String
    @Binding var car: RestAPI.Car?

    @State private var lifetime: CRMLifetime? = nil
    @State private var months: [CRMMonthly] = []
    @State private var monthRows: [MonthRow] = []
    @State private var trips: [CRMTrip] = []
    @State private var charges: [CRMChargeHistory] = []
    @State private var loadingSummary = true
    @State private var loadingTrips = true
    @State private var failed = false
    @State private var tripsCapped = false

    @State private var period: Period = .days30
    @State private var trendMetric: TrendMetric = .distance
    @State private var trendSelection: Date? = nil
    @State private var tripSort: TripSort = .recent
    @State private var monthMetric: TrendMetric = .distance

    private var session: SessionBindings {
        SessionBindings(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car)
    }

    // MARK: Options

    enum Period: String, CaseIterable, Identifiable {
        case days30, days90, year, all
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .days30: return "30 days"
            case .days90: return "90 days"
            case .year: return "12 months"
            case .all: return "All"
            }
        }
        var since: Date? {
            let cal = Calendar.current
            switch self {
            case .days30: return cal.date(byAdding: .day, value: -30, to: Date())
            case .days90: return cal.date(byAdding: .day, value: -90, to: Date())
            case .year: return cal.date(byAdding: .month, value: -12, to: Date())
            case .all: return nil
            }
        }
        var bucket: Calendar.Component {
            switch self {
            case .days30: return .day
            case .days90: return .weekOfYear
            case .year, .all: return .month
            }
        }
    }

    enum TrendMetric: String, CaseIterable, Identifiable {
        case distance, energy, efficiency, trips
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .distance: return "Distance"
            case .energy: return "Energy"
            case .efficiency: return "Efficiency"
            case .trips: return "Trips"
            }
        }
    }

    enum TripSort: String, CaseIterable, Identifiable {
        case recent, longest, mostEfficient, leastEfficient
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .recent: return "Most recent"
            case .longest: return "Longest"
            case .mostEfficient: return "Most efficient"
            case .leastEfficient: return "Least efficient"
            }
        }
    }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                if loadingTrips && trips.isEmpty {
                    ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.vertical, 60)
                } else if trips.isEmpty && charges.isEmpty {
                    emptyState
                } else {
                    summarySection
                    if !trips.isEmpty {
                        trendSection
                        efficiencySection
                        energySection
                        drivingSection
                        habitsSection
                    }
                    if !charges.isEmpty { chargingSection }
                    batterySection
                    if !trips.isEmpty { tripTableSection }
                }

                if let lifetime { lifetimeSection(lifetime) }
                if !monthRows.isEmpty { monthlySection }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(TeslaTheme.background.ignoresSafeArea())
        .navigationTitle(Text("Insights"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadSummary()
            await loadPeriod()
        }
        .task { await loadSummary() }
        .task(id: period) {
            trendSelection = nil
            await loadPeriod()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 40, weight: .ultraLight))
            Text("No driving data in this period")
                .font(.headline)
            Text(failed
                 ? "Could not load insights from the server. Pull down to try again."
                 : "Insights appear once the car has uploaded probe (CARWINGS driving) data.")
                .font(.footnote)
                .foregroundStyle(TeslaTheme.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 24)
    }

    // MARK: Summary

    private var totals: TripTotals { TripTotals(trips) }

    private var chargedKWh: Double { charges.compactMap(\.addedKWh).reduce(0, +) }

    private var summarySection: some View {
        let t = totals
        return VStack(alignment: .leading, spacing: 10) {
            TeslaSectionTitle(text: "Summary")
            TeslaCard {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(formatEfficiency(t.whPerKm))
                            .font(.system(size: 44, weight: .thin, design: .rounded))
                            .monospacedDigit()
                        Text("Average consumption")
                            .font(.caption)
                            .foregroundStyle(TeslaTheme.secondary)
                    }
                    HStack {
                        TeslaMetric(value: fmtDistance(t.km, digits: 0), caption: "Driven", icon: "road.lanes")
                        TeslaMetric(value: "\(t.count)", caption: "Trips", icon: "point.topleft.down.to.point.bottomright.curvepath")
                    }
                    HStack {
                        TeslaMetric(value: fmt(t.kwh, "kWh", digits: 1), caption: "Energy used", icon: "bolt")
                        TeslaMetric(value: fmt(t.regenKWh, "kWh", digits: 1), caption: "Regenerated", icon: "leaf")
                    }
                    HStack {
                        TeslaMetric(value: formatHours(t.seconds), caption: "Time driving", icon: "steeringwheel")
                        TeslaMetric(value: t.count > 0 ? fmtDistance(t.km / Double(t.count), digits: 1) : "–", caption: "Average trip", icon: "ruler")
                    }
                    if !charges.isEmpty {
                        HStack {
                            TeslaMetric(value: fmt(chargedKWh, "kWh", digits: 1), caption: "Charged", icon: "ev.plug.ac.type.2")
                            TeslaMetric(value: "\(charges.count)", caption: "Charging sessions", icon: "bolt.car")
                        }
                    }
                }
            }
            if tripsCapped {
                Text("Showing the most recent \(trips.count) trips.")
                    .font(.caption2)
                    .foregroundStyle(TeslaTheme.tertiary)
                    .padding(.horizontal, 4)
            }
        }
    }

    // MARK: Trend

    private struct TrendPoint: Identifiable {
        let id: Date
        let value: Double
    }

    private var buckets: [(start: Date, totals: TripTotals)] {
        let cal = Calendar.current
        var dict: [Date: TripTotals] = [:]
        for t in trips {
            let key = cal.dateInterval(of: period.bucket, for: t.startTs)?.start ?? t.startTs
            dict[key, default: TripTotals()].add(t)
        }
        return dict.map { (start: $0.key, totals: $0.value) }.sorted { $0.start < $1.start }
    }

    private func value(_ t: TripTotals, _ metric: TrendMetric) -> Double? {
        switch metric {
        case .distance: return distanceValue(t.km)
        case .energy: return t.kwh
        case .efficiency: return t.whPerKm.map(efficiencyValue)
        case .trips: return Double(t.count)
        }
    }

    private var trendPoints: [TrendPoint] {
        buckets.compactMap { b in
            value(b.totals, trendMetric).map { TrendPoint(id: b.start, value: $0) }
        }
    }

    private var selectedTrendPoint: TrendPoint? {
        guard let trendSelection else { return nil }
        let key = Calendar.current.dateInterval(of: period.bucket, for: trendSelection)?.start
        return trendPoints.first { $0.id == key }
    }

    private func formatMetric(_ v: Double, _ metric: TrendMetric) -> String {
        switch metric {
        case .distance: return fmt(v, distanceUnit(), digits: v < 100 ? 1 : 0)
        case .energy: return fmt(v, "kWh", digits: 1)
        case .efficiency: return fmt(v, efficiencyUnit(), digits: 0)
        case .trips: return fmt(v, digits: 0)
        }
    }

    private func bucketLabel(_ d: Date) -> String {
        switch period.bucket {
        case .day: return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        case .weekOfYear: return String(format: NSLocalizedString("Week of %@", comment: ""), d.formatted(.dateTime.day().month(.abbreviated)))
        default: return d.formatted(.dateTime.month(.wide).year())
        }
    }

    private var trendHeadline: (value: String, caption: String) {
        if let p = selectedTrendPoint {
            return (formatMetric(p.value, trendMetric), bucketLabel(p.id))
        }
        let t = totals
        let all = value(t, trendMetric) ?? 0
        let caption: String
        switch trendMetric {
        case .efficiency: caption = NSLocalizedString("Average for the period", comment: "")
        default: caption = NSLocalizedString("Total for the period", comment: "")
        }
        return (formatMetric(all, trendMetric), caption)
    }

    private var selectionHint: String {
        switch period.bucket {
        case .day: return NSLocalizedString("Touch and hold the chart to see a single day.", comment: "")
        case .weekOfYear: return NSLocalizedString("Touch and hold the chart to see a single week.", comment: "")
        default: return NSLocalizedString("Touch and hold the chart to see a single month.", comment: "")
        }
    }

    private var trendSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TeslaSectionTitle(text: "Trend")
            TeslaCard {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Metric", selection: $trendMetric) {
                        ForEach(TrendMetric.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(trendHeadline.value)
                            .font(.system(size: 28, weight: .light, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(trendHeadline.caption)
                            .font(.caption)
                            .foregroundStyle(TeslaTheme.secondary)
                    }

                    trendChart
                        .frame(height: 190)

                    Text(selectionHint)
                        .font(.caption2)
                        .foregroundStyle(TeslaTheme.tertiary)
                }
            }
        }
    }

    private var trendChart: some View {
        let selectedID = selectedTrendPoint?.id
        return Chart(trendPoints) { p in
            BarMark(
                x: .value("Date", p.id, unit: period.bucket),
                y: .value("Value", p.value)
            )
            .foregroundStyle(TeslaTheme.series[0])
            .cornerRadius(4)
            .opacity(selectedID == nil || selectedID == p.id ? 1 : 0.35)
        }
        .chartXSelection(value: $trendSelection)
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisGridLine().foregroundStyle(TeslaTheme.hairline)
                AxisValueLabel()
            }
        }
        .animation(.easeInOut, value: trendMetric)
    }

    // MARK: Efficiency vs temperature

    private struct TempPoint: Identifiable {
        let id: Int
        let temp: Double
        let efficiency: Double
    }

    private var usesFahrenheit: Bool {
        UnitTemperature(forLocale: .current).symbol == UnitTemperature.fahrenheit.symbol
    }
    private var tempUnit: String { usesFahrenheit ? "°F" : "°C" }

    private var tempPoints: [TempPoint] {
        trips.enumerated().compactMap { index, t in
            guard (t.distance ?? 0) >= 2, let temp = t.outsideTemp, let eff = t.usedWhPerKm, eff > 20, eff < 600 else { return nil }
            let shownTemp = usesFahrenheit ? temp * 9 / 5 + 32 : temp
            return TempPoint(id: index, temp: shownTemp, efficiency: efficiencyValue(eff))
        }
    }

    private var coldPenalty: Double? {
        let cold = trips.filter { ($0.outsideTemp ?? 99) < 5 && ($0.distance ?? 0) >= 2 }
        let warm = trips.filter { ($0.outsideTemp ?? -99) > 15 && ($0.distance ?? 0) >= 2 }
        guard cold.count >= 3, warm.count >= 3,
              let c = TripTotals(cold).whPerKm, let w = TripTotals(warm).whPerKm, w > 0 else { return nil }
        return (c / w - 1) * 100
    }

    @ViewBuilder
    private var efficiencySection: some View {
        let points = tempPoints
        if points.count >= 3 {
            VStack(alignment: .leading, spacing: 10) {
                TeslaSectionTitle(text: "Efficiency and temperature")
                TeslaCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Chart(points) { p in
                            PointMark(
                                x: .value("Outside temperature", p.temp),
                                y: .value("Efficiency", p.efficiency)
                            )
                            .symbolSize(48)
                            .foregroundStyle(TeslaTheme.series[0].opacity(0.85))
                        }
                        .chartXAxisLabel(tempUnit, alignment: .trailing)
                        .chartYAxisLabel(efficiencyUnit(), position: .leading)
                        .chartYScale(domain: .automatic(includesZero: false))
                        .chartYAxis {
                            AxisMarks(position: .leading) { _ in
                                AxisGridLine().foregroundStyle(TeslaTheme.hairline)
                                AxisValueLabel()
                            }
                        }
                        .frame(height: 200)

                        if let penalty = coldPenalty {
                            Label {
                                Text(penalty >= 0
                                     ? String(format: NSLocalizedString("Trips below 5 °C use %.0f%% more energy than trips above 15 °C.", comment: ""), penalty)
                                     : String(format: NSLocalizedString("Trips below 5 °C use %.0f%% less energy than trips above 15 °C.", comment: ""), -penalty))
                            } icon: {
                                Image(systemName: "thermometer.snowflake")
                            }
                            .font(.footnote)
                        }
                        Text("Each dot is a trip of 2 km or more.")
                            .font(.caption2)
                            .foregroundStyle(TeslaTheme.tertiary)
                    }
                }
            }
        }
    }

    // MARK: Energy breakdown

    @ViewBuilder
    private var energySection: some View {
        let motor = trips.compactMap(\.motorConsumption).reduce(0, +)
        let ac = trips.compactMap(\.airconConsumption).reduce(0, +)
        let aux = trips.compactMap(\.auxiliaryConsumption).reduce(0, +)
        let idle = trips.compactMap(\.idleConsumption).reduce(0, +)
        let total = motor + ac + aux + idle
        if total > 0 {
            VStack(alignment: .leading, spacing: 10) {
                TeslaSectionTitle(text: "Where the energy went")
                TeslaCard {
                    VStack(alignment: .leading, spacing: 14) {
                        ShareBar(parts: [
                            ShareBar.Part(id: "motor", value: motor, color: TeslaTheme.series[0]),
                            ShareBar.Part(id: "ac", value: ac, color: TeslaTheme.series[1]),
                            ShareBar.Part(id: "aux", value: aux, color: TeslaTheme.series[2]),
                            ShareBar.Part(id: "idle", value: idle, color: TeslaTheme.series[3]),
                        ].filter { $0.value > 0 })
                        LegendRow(color: TeslaTheme.series[0], title: "Motor", value: share(motor, of: total))
                        LegendRow(color: TeslaTheme.series[1], title: "Climate", value: share(ac, of: total))
                        LegendRow(color: TeslaTheme.series[2], title: "Auxiliary", value: share(aux, of: total))
                        LegendRow(color: TeslaTheme.series[3], title: "Idle", value: share(idle, of: total))
                    }
                }
            }
        }
    }

    private func share(_ wh: Double, of total: Double) -> String {
        let pct = total > 0 ? wh / total * 100 : 0
        return "\(fmt(wh / 1000, "kWh", digits: 1)) · \(fmt(pct, "%", digits: 0))"
    }

    // MARK: Driving style

    @ViewBuilder
    private var drivingSection: some View {
        let t = totals
        let highway = trips.compactMap(\.highwayDrivingTime).reduce(0, +)
        let idling = trips.compactMap(\.idlingTime).reduce(0, +)
        let other = max(0, t.seconds - highway - idling)
        let accels = trips.compactMap(\.suddenAccelerations).reduce(0, +)
        let decels = trips.compactMap(\.suddenDecelerations).reduce(0, +)
        let per100 = t.km > 10 ? 100 / distanceValue(t.km) : nil
        let topSpeed = trips.compactMap(\.maxSpeed).max()
        let avgSpeed: Double? = t.seconds > 0 ? t.km / (Double(t.seconds) / 3600) : nil

        VStack(alignment: .leading, spacing: 10) {
            TeslaSectionTitle(text: "Driving style")
            TeslaCard {
                VStack(alignment: .leading, spacing: 18) {
                    if t.seconds > 0 {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Time behind the wheel").font(.subheadline.weight(.medium))
                            ShareBar(parts: [
                                ShareBar.Part(id: "hw", value: Double(highway), color: TeslaTheme.series[0]),
                                ShareBar.Part(id: "other", value: Double(other), color: TeslaTheme.series[2]),
                                ShareBar.Part(id: "idle", value: Double(idling), color: TeslaTheme.series[3]),
                            ].filter { $0.value > 0 })
                            LegendRow(color: TeslaTheme.series[0], title: "Highway", value: fmtHHMM(highway))
                            LegendRow(color: TeslaTheme.series[2], title: "Other roads", value: fmtHHMM(other))
                            LegendRow(color: TeslaTheme.series[3], title: "Idling", value: fmtHHMM(idling))
                        }
                    }
                    HStack {
                        TeslaMetric(value: formatSpeed(avgSpeed, digits: 0), caption: "Average speed", icon: "speedometer")
                        TeslaMetric(value: formatSpeed(topSpeed, digits: 0), caption: "Top speed", icon: "gauge.with.dots.needle.100percent")
                    }
                    HStack {
                        TeslaMetric(value: per100.map { fmt(Double(accels) * $0, digits: 1) } ?? "\(accels)",
                                    caption: usingMile() ? "Hard accelerations / 100 mi" : "Hard accelerations / 100 km",
                                    icon: "arrow.up.right.circle")
                        TeslaMetric(value: per100.map { fmt(Double(decels) * $0, digits: 1) } ?? "\(decels)",
                                    caption: usingMile() ? "Hard braking / 100 mi" : "Hard braking / 100 km",
                                    icon: "arrow.down.circle")
                    }
                }
            }
        }
    }

    // MARK: Habits

    private struct CountPoint: Identifiable {
        let id: String
        let order: Int
        let count: Int
    }

    private var hourPoints: [CountPoint] {
        var counts = Array(repeating: 0, count: 24)
        let cal = Calendar.current
        for t in trips { counts[cal.component(.hour, from: t.startTs)] += 1 }
        return counts.enumerated().map { CountPoint(id: String($0.offset), order: $0.offset, count: $0.element) }
    }

    private var weekdayPoints: [CountPoint] {
        let cal = Calendar.current
        var counts = Array(repeating: 0, count: 7)
        for t in trips { counts[cal.component(.weekday, from: t.startTs) - 1] += 1 }
        let symbols = cal.shortWeekdaySymbols
        return (0..<7).map { i in
            let idx = (cal.firstWeekday - 1 + i) % 7
            return CountPoint(id: symbols[idx], order: i, count: counts[idx])
        }
    }

    private var lengthPoints: [CountPoint] {
        let edges: [Double] = [5, 15, 30, 60]
        let unit = distanceUnit()
        var counts = Array(repeating: 0, count: edges.count + 1)
        for t in trips {
            let d = distanceValue(t.distance ?? 0)
            let idx = edges.firstIndex { d < $0 } ?? edges.count
            counts[idx] += 1
        }
        let labels = ["< 5", "5–15", "15–30", "30–60", "60+"].map { "\($0) \(unit)" }
        return labels.enumerated().map { CountPoint(id: $0.element, order: $0.offset, count: counts[$0.offset]) }
    }

    private var habitsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TeslaSectionTitle(text: "When and how far")
            TeslaCard {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Trips by start time").font(.subheadline.weight(.medium))
                        Chart(hourPoints) { p in
                            BarMark(x: .value("Hour", Double(p.order)), y: .value("Trips", p.count))
                                .foregroundStyle(TeslaTheme.series[0])
                                .cornerRadius(3)
                        }
                        .chartXScale(domain: -0.5...23.5)
                        .chartXAxis {
                            AxisMarks(values: [0.0, 6.0, 12.0, 18.0, 23.0]) { v in
                                AxisValueLabel {
                                    if let h = v.as(Double.self) { Text(String(format: "%02d", Int(h))) }
                                }
                            }
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading) { _ in
                                AxisGridLine().foregroundStyle(TeslaTheme.hairline)
                                AxisValueLabel()
                            }
                        }
                        .frame(height: 130)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Trips by weekday").font(.subheadline.weight(.medium))
                        countChart(weekdayPoints)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Trip length").font(.subheadline.weight(.medium))
                        countChart(lengthPoints)
                    }
                }
            }
        }
    }

    private func countChart(_ points: [CountPoint]) -> some View {
        Chart(points) { p in
            BarMark(x: .value("Group", p.id), y: .value("Trips", p.count))
                .foregroundStyle(TeslaTheme.series[0])
                .cornerRadius(4)
                .annotation(position: .top, spacing: 2) {
                    if p.count > 0 {
                        Text("\(p.count)").font(.caption2).foregroundStyle(TeslaTheme.secondary)
                    }
                }
        }
        .chartXScale(domain: points.sorted { $0.order < $1.order }.map(\.id))
        .chartYAxis(.hidden)
        .frame(height: 120)
    }

    // MARK: Charging

    private struct ChargePoint: Identifiable {
        let id: String
        let start: Date
        let kind: String
        let kwh: Double
    }

    private var acLabel: String { NSLocalizedString("AC", comment: "Normal charging") }
    private var dcLabel: String { NSLocalizedString("Quick charge", comment: "DC charging") }

    private var chargePoints: [ChargePoint] {
        let cal = Calendar.current
        var dict: [String: ChargePoint] = [:]
        for c in charges {
            guard let kwh = c.addedKWh else { continue }
            let start = cal.dateInterval(of: period.bucket, for: c.startTime)?.start ?? c.startTime
            let kind = c.isQuick ? dcLabel : acLabel
            let key = "\(start.timeIntervalSince1970)-\(kind)"
            let previous = dict[key]?.kwh ?? 0
            dict[key] = ChargePoint(id: key, start: start, kind: kind, kwh: previous + kwh)
        }
        return dict.values.sorted { $0.start < $1.start }
    }

    private var chargingSection: some View {
        let quick = charges.filter(\.isQuick)
        let normal = charges.filter { !$0.isQuick }
        let quickKWh = quick.compactMap(\.addedKWh).reduce(0, +)
        let normalKWh = normal.compactMap(\.addedKWh).reduce(0, +)
        let avgMinutes = charges.isEmpty ? 0 : charges.map(\.minutes).reduce(0, +) / charges.count

        return VStack(alignment: .leading, spacing: 10) {
            TeslaSectionTitle(text: "Charging")
            TeslaCard {
                VStack(alignment: .leading, spacing: 16) {
                    if !chargePoints.isEmpty {
                        Chart(chargePoints) { p in
                            BarMark(
                                x: .value("Date", p.start, unit: period.bucket),
                                y: .value("kWh", p.kwh)
                            )
                            .foregroundStyle(by: .value("Type", p.kind))
                            .cornerRadius(3)
                        }
                        .chartForegroundStyleScale(domain: [acLabel, dcLabel], range: [TeslaTheme.series[0], TeslaTheme.series[1]])
                        .chartLegend(position: .top, alignment: .leading)
                        .chartYAxisLabel("kWh", position: .leading)
                        .chartYAxis {
                            AxisMarks(position: .leading) { _ in
                                AxisGridLine().foregroundStyle(TeslaTheme.hairline)
                                AxisValueLabel()
                            }
                        }
                        .frame(height: 170)
                    }
                    LegendRow(color: TeslaTheme.series[0], title: "AC sessions",
                              value: "\(normal.count) · \(fmt(normalKWh, "kWh", digits: 1))")
                    LegendRow(color: TeslaTheme.series[1], title: "Quick-charge sessions",
                              value: "\(quick.count) · \(fmt(quickKWh, "kWh", digits: 1))")
                    HStack {
                        TeslaMetric(value: formatMinutes(avgMinutes), caption: "Average session", icon: "clock")
                        TeslaMetric(value: charges.isEmpty ? "–" : fmt(Double(quick.count) / Double(charges.count) * 100, "%", digits: 0),
                                    caption: "Quick-charge share", icon: "bolt.circle")
                    }
                    Text("Energy added is estimated from the battery GID counter.")
                        .font(.caption2)
                        .foregroundStyle(TeslaTheme.tertiary)
                }
            }
        }
    }

    // MARK: Battery

    private struct SohPoint: Identifiable {
        let id: Date
        let soh: Double
    }

    private var sohPoints: [SohPoint] {
        let cal = Calendar.current
        var dict: [Date: (sum: Double, n: Int)] = [:]
        for t in trips {
            guard let soh = t.sohEnd ?? t.sohStart, soh > 0, soh <= 100 else { continue }
            let key = cal.dateInterval(of: period.bucket, for: t.startTs)?.start ?? t.startTs
            let cur = dict[key] ?? (0, 0)
            dict[key] = (cur.sum + Double(soh), cur.n + 1)
        }
        return dict.map { SohPoint(id: $0.key, soh: $0.value.sum / Double($0.value.n)) }.sorted { $0.id < $1.id }
    }

    @ViewBuilder
    private var batterySection: some View {
        let points = sohPoints
        if points.count >= 2 {
            let change = (points.last?.soh ?? 0) - (points.first?.soh ?? 0)
            VStack(alignment: .leading, spacing: 10) {
                TeslaSectionTitle(text: "Battery health")
                TeslaCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            TeslaMetric(value: fmt(points.last?.soh, "%", digits: 0), caption: "State of health", icon: "heart")
                            TeslaMetric(value: (change >= 0 ? "+" : "") + fmt(change, "%", digits: 1), caption: "Change in period", icon: "chart.line.downtrend.xyaxis")
                        }
                        Chart(points) { p in
                            LineMark(x: .value("Date", p.id, unit: period.bucket), y: .value("SOH", p.soh))
                                .foregroundStyle(TeslaTheme.series[2])
                                .lineStyle(StrokeStyle(lineWidth: 2))
                                .interpolationMethod(.monotone)
                            PointMark(x: .value("Date", p.id, unit: period.bucket), y: .value("SOH", p.soh))
                                .foregroundStyle(TeslaTheme.series[2])
                                .symbolSize(30)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .chartYAxis {
                            AxisMarks(position: .leading) { _ in
                                AxisGridLine().foregroundStyle(TeslaTheme.hairline)
                                AxisValueLabel()
                            }
                        }
                        .frame(height: 150)
                        Text("State of health as reported by the battery controller at the end of each trip.")
                            .font(.caption2)
                            .foregroundStyle(TeslaTheme.tertiary)
                    }
                }
            }
        }
    }

    // MARK: Trip table

    private var sortedTrips: [CRMTrip] {
        switch tripSort {
        case .recent:
            return trips.sorted { $0.startTs > $1.startTs }
        case .longest:
            return trips.sorted { ($0.distance ?? 0) > ($1.distance ?? 0) }
        case .mostEfficient:
            return trips.filter { $0.usedWhPerKm != nil && ($0.distance ?? 0) >= 2 }
                .sorted { ($0.usedWhPerKm ?? 0) < ($1.usedWhPerKm ?? 0) }
        case .leastEfficient:
            return trips.filter { $0.usedWhPerKm != nil && ($0.distance ?? 0) >= 2 }
                .sorted { ($0.usedWhPerKm ?? 0) > ($1.usedWhPerKm ?? 0) }
        }
    }

    private var tripTableSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TeslaSectionTitle(text: "Trips")
                Spacer()
                Menu {
                    Picker("Sort", selection: $tripSort) {
                        ForEach(TripSort.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    Label {
                        Text(tripSort.title)
                    } icon: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .font(.footnote)
                    .foregroundStyle(TeslaTheme.active)
                }
            }
            VStack(spacing: 0) {
                TripTableHeader()
                ForEach(Array(sortedTrips.prefix(20).enumerated()), id: \.offset) { index, trip in
                    Divider().overlay(TeslaTheme.hairline)
                    NavigationLink {
                        TripInfoView(trip: trip, car: $car, session: session)
                    } label: {
                        TripTableRow(trip: trip)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(TeslaTheme.surface))
            Text("Tap a trip for its route, energy profile and battery details.")
                .font(.caption2)
                .foregroundStyle(TeslaTheme.tertiary)
                .padding(.horizontal, 4)
        }
    }

    // MARK: Lifetime

    private func lifetimeSection(_ l: CRMLifetime) -> some View {
        let km = l.mileage ?? 0
        let usedKWh = (l.consumption ?? 0) / 1000
        let regenKWh = (l.regen ?? 0) / 1000
        let whPerKm: Double? = km > 1 ? (l.consumption ?? 0) / km : nil
        let regenShare: Double? = (l.consumption ?? 0) > 0 ? (l.regen ?? 0) / (l.consumption ?? 1) * 100 : nil

        return VStack(alignment: .leading, spacing: 10) {
            TeslaSectionTitle(text: "Lifetime")
            TeslaCard {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(formatEfficiency(whPerKm))
                            .font(.system(size: 34, weight: .thin, design: .rounded))
                            .monospacedDigit()
                        Text("Lifetime average consumption")
                            .font(.caption)
                            .foregroundStyle(TeslaTheme.secondary)
                    }
                    HStack {
                        TeslaMetric(value: fmtDistance(km, digits: 0), caption: "Driven", icon: "road.lanes")
                        TeslaMetric(value: String(format: "%.0f kWh", usedKWh), caption: "Energy used", icon: "bolt")
                    }
                    HStack {
                        TeslaMetric(value: String(format: "%.0f kWh", regenKWh), caption: "Regenerated", icon: "leaf")
                        TeslaMetric(value: regenShare.map { String(format: "%.0f%%", $0) } ?? "–", caption: "Recovered by regen", icon: "arrow.triangle.2.circlepath")
                    }
                    HStack {
                        TeslaMetric(value: formatHours(l.runningTime), caption: "Time driving", icon: "steeringwheel")
                        TeslaMetric(value: formatSpeed(l.averageSpeed, digits: 0), caption: "Average speed", icon: "speedometer")
                    }
                    HStack {
                        TeslaMetric(value: formatHours(l.airconUsage), caption: "Climate on", icon: "fan")
                        TeslaMetric(value: formatHours(l.headlightOnTime), caption: "Headlights on", icon: "headlight.low.beam")
                    }
                }
            }
            if let updated = relativeTime(l.lastUpdated) {
                Text("Updated \(updated)")
                    .font(.caption2)
                    .foregroundStyle(TeslaTheme.tertiary)
                    .padding(.horizontal, 4)
            }
        }
    }

    // MARK: Monthly

    /// One calendar month. Built from the trips, with the server's monthly summaries filling in
    /// months that have no trip data.
    struct MonthRow: Identifiable {
        let id: Date
        var km: Double
        var kwh: Double
        var trips: Int
        var whPerKm: Double?
    }

    static func buildMonths(trips: [CRMTrip], server: [CRMMonthly]) -> [MonthRow] {
        let cal = Calendar.current
        let monthStart = { (d: Date) in cal.dateInterval(of: .month, for: d)?.start ?? d }
        var byMonth: [Date: TripTotals] = [:]
        for t in trips { byMonth[monthStart(t.startTs), default: TripTotals()].add(t) }
        var rows = byMonth.map { MonthRow(id: $0.key, km: $0.value.km, kwh: $0.value.kwh, trips: $0.value.count, whPerKm: $0.value.whPerKm) }
        let covered = Set(rows.map(\.id))
        for m in server {
            let key = monthStart(m.start)
            guard !covered.contains(key) else { continue }
            let km = m.distance ?? 0
            let wh = m.consumedTotalWh ?? 0
            rows.append(MonthRow(id: key, km: km, kwh: wh / 1000, trips: m.tripCount ?? 0, whPerKm: km > 1 && wh > 0 ? wh / km : nil))
        }
        return rows.sorted { $0.id < $1.id }
    }

    private var chartMonths: [MonthRow] { Array(monthRows.suffix(12)) }

    private var monthPoints: [TrendPoint] {
        chartMonths.compactMap { m in
            switch monthMetric {
            case .distance: return TrendPoint(id: m.id, value: distanceValue(m.km))
            case .energy: return TrendPoint(id: m.id, value: m.kwh)
            case .trips: return TrendPoint(id: m.id, value: Double(m.trips))
            case .efficiency: return m.whPerKm.map { TrendPoint(id: m.id, value: efficiencyValue($0)) }
            }
        }
    }

    /// Average Wh/km over the months in the chart, weighted by distance.
    private var monthAverageWhPerKm: Double? {
        let rated = chartMonths.filter { $0.whPerKm != nil }
        let km = rated.map(\.km).reduce(0, +)
        guard km > 1 else { return nil }
        return rated.map { $0.whPerKm! * $0.km }.reduce(0, +) / km
    }

    private func monthBarColor(_ value: Double) -> Color {
        guard monthMetric == .efficiency, let avg = monthAverageWhPerKm else { return TeslaTheme.series[0] }
        return value <= efficiencyValue(avg) ? TeslaTheme.charging : TeslaTheme.climateHot
    }

    private var monthlySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TeslaSectionTitle(text: "By month")
            TeslaCard {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Metric", selection: $monthMetric) {
                        ForEach(TrendMetric.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Chart {
                        ForEach(monthPoints) { p in
                            BarMark(
                                x: .value("Month", p.id, unit: .month),
                                y: .value("Value", p.value)
                            )
                            .foregroundStyle(monthBarColor(p.value))
                            .cornerRadius(4)
                        }
                        if monthMetric == .efficiency, let avg = monthAverageWhPerKm {
                            RuleMark(y: .value("Average", efficiencyValue(avg)))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .month)) { _ in
                            AxisValueLabel(format: .dateTime.month(.narrow))
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { _ in
                            AxisGridLine().foregroundStyle(TeslaTheme.hairline)
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 180)
                    .animation(.easeInOut, value: monthMetric)

                    if monthMetric == .efficiency, let avg = monthAverageWhPerKm {
                        Text(String(format: NSLocalizedString("Dashed line: average %@. Green months used less than average, orange more.", comment: ""), formatEfficiency(avg)))
                            .font(.caption2)
                            .foregroundStyle(TeslaTheme.tertiary)
                    }
                }
            }
            if monthRows.contains(where: { $0.whPerKm != nil }) {
                MonthEfficiencyCard(months: monthRows)
            }
            MonthTable(months: Array(monthRows.reversed().prefix(12)))
        }
    }

    // MARK: Loading

    private func loadSummary() async {
        guard let vin = car?.vin else { return }
        loadingSummary = true
        do {
            lifetime = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).probe.lifetime.get).value
            }
        } catch {
            print("Lifetime stats unavailable: \(error)")
        }
        do {
            months = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).probe.monthly.get(page: nil, pageSize: 24)).value.results
            }
        } catch {
            print("Monthly stats unavailable: \(error)")
        }
        // The months are counted from the trips themselves, the same way as the rest of this screen
        let cal = Calendar.current
        let thisMonth = cal.dateInterval(of: .month, for: Date())?.start ?? Date()
        let since = cal.date(byAdding: .month, value: -12, to: thisMonth)
        let monthTrips = (try? await ProbeLoader.trips(session, vin: vin, since: since, maxPages: 30).trips) ?? []
        monthRows = Self.buildMonths(trips: monthTrips, server: months)
        loadingSummary = false
    }

    private func loadPeriod() async {
        guard let vin = car?.vin else { return }
        loadingTrips = true
        failed = false
        let since = period.since
        do {
            let result = try await ProbeLoader.trips(session, vin: vin, since: since)
            trips = result.trips
            tripsCapped = !result.complete
        } catch is CancellationError {
            return
        } catch {
            print("Trips unavailable: \(error)")
            failed = true
            trips = []
        }
        do {
            charges = try await ProbeLoader.chargeSessions(session, vin: vin, since: since)
        } catch {
            print("Charging history unavailable: \(error)")
            charges = []
        }
        loadingTrips = false
    }
}

// MARK: - Table pieces

private struct TripTableHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Date").frame(maxWidth: .infinity, alignment: .leading)
            Text(distanceUnit()).frame(width: 52, alignment: .trailing)
            Text("kWh").frame(width: 44, alignment: .trailing)
            Text(efficiencyUnit()).frame(width: 58, alignment: .trailing)
            Spacer().frame(width: 10)
        }
        .font(.caption2.weight(.semibold))
        .textCase(.uppercase)
        .foregroundStyle(TeslaTheme.tertiary)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

private struct TripTableRow: View {
    let trip: CRMTrip

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(trip.startTs.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                    .font(.system(size: 14, weight: .medium))
                Text(fmtHHMM(trip.durationSeconds))
                    .font(.caption2)
                    .foregroundStyle(TeslaTheme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(fmt(distanceValue(trip.distance ?? 0), digits: 1)).frame(width: 52, alignment: .trailing)
            Text(fmt(trip.usedKWh, digits: 1)).frame(width: 44, alignment: .trailing)
            Text(fmt(trip.usedWhPerKm.map(efficiencyValue), digits: 0)).frame(width: 58, alignment: .trailing)
            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundStyle(TeslaTheme.tertiary)
                .frame(width: 10)
        }
        .font(.system(size: 14).monospacedDigit())
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

private struct MonthTable: View {
    let months: [TeslaInsightsView.MonthRow]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Month").frame(maxWidth: .infinity, alignment: .leading)
                Text(distanceUnit()).frame(width: 52, alignment: .trailing)
                Text("Trips").frame(width: 40, alignment: .trailing)
                Text("kWh").frame(width: 44, alignment: .trailing)
                Text(efficiencyUnit()).frame(width: 58, alignment: .trailing)
            }
            .font(.caption2.weight(.semibold))
            .textCase(.uppercase)
            .foregroundStyle(TeslaTheme.tertiary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            ForEach(months) { m in
                Divider().overlay(TeslaTheme.hairline)
                HStack(spacing: 8) {
                    Text(m.id.formatted(.dateTime.month(.abbreviated).year()))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(fmt(distanceValue(m.km), digits: 0)).frame(width: 52, alignment: .trailing)
                    Text(fmt(m.trips)).frame(width: 40, alignment: .trailing)
                    Text(fmt(m.kwh, digits: 0)).frame(width: 44, alignment: .trailing)
                    Text(fmt(m.whPerKm.map(efficiencyValue), digits: 0)).frame(width: 58, alignment: .trailing)
                }
                .font(.system(size: 14).monospacedDigit())
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(TeslaTheme.surface))
    }
}

/// Each month's consumption next to the month before it, with the best and worst month.
private struct MonthEfficiencyCard: View {
    let months: [TeslaInsightsView.MonthRow]

    private var rated: [TeslaInsightsView.MonthRow] { months.filter { $0.whPerKm != nil } }

    private func previous(_ m: TeslaInsightsView.MonthRow) -> TeslaInsightsView.MonthRow? {
        rated.last { $0.id < m.id }
    }

    private func yearBefore(_ m: TeslaInsightsView.MonthRow) -> TeslaInsightsView.MonthRow? {
        guard let d = Calendar.current.date(byAdding: .year, value: -1, to: m.id) else { return nil }
        return rated.first { $0.id == d }
    }

    /// Percent change in Wh/km. Negative means the car used less.
    private func change(_ now: TeslaInsightsView.MonthRow, _ then: TeslaInsightsView.MonthRow?) -> Double? {
        guard let a = now.whPerKm, let b = then?.whPerKm, b > 0 else { return nil }
        return (a - b) / b * 100
    }

    private func monthName(_ d: Date) -> String {
        d.formatted(.dateTime.month(.wide).year())
    }

    var body: some View {
        let latest = rated.last
        let shown = Array(rated.suffix(12))
        let best = shown.min { $0.whPerKm! < $1.whPerKm! }
        let worst = shown.max { $0.whPerKm! < $1.whPerKm! }
        let top = shown.compactMap(\.whPerKm).max() ?? 1

        return VStack(alignment: .leading, spacing: 10) {
            TeslaSectionTitle(text: "Efficiency month by month")
            TeslaCard {
                VStack(alignment: .leading, spacing: 18) {
                    if let latest {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(formatEfficiency(latest.whPerKm))
                                .font(.system(size: 34, weight: .thin, design: .rounded))
                                .monospacedDigit()
                            Text(monthName(latest.id).capitalized)
                                .font(.caption)
                                .foregroundStyle(TeslaTheme.secondary)
                            if let prev = previous(latest), let c = change(latest, prev) {
                                ChangeLabel(percent: c, against: monthName(prev.id))
                            }
                            if let last = yearBefore(latest), let c = change(latest, last) {
                                ChangeLabel(percent: c, against: monthName(last.id))
                            }
                        }
                    }

                    if shown.count >= 2, let best, let worst {
                        HStack {
                            TeslaMetric(value: formatEfficiency(best.whPerKm), caption: "Best month", icon: "leaf")
                            TeslaMetric(value: formatEfficiency(worst.whPerKm), caption: "Highest use", icon: "thermometer.snowflake")
                        }
                        HStack {
                            Text(monthName(best.id).capitalized).frame(maxWidth: .infinity, alignment: .leading)
                            Text(monthName(worst.id).capitalized).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.caption2)
                        .foregroundStyle(TeslaTheme.tertiary)
                    }

                    VStack(spacing: 10) {
                        ForEach(shown.reversed()) { m in
                            HStack(spacing: 10) {
                                Text(m.id.formatted(.dateTime.month(.abbreviated).year(.twoDigits)))
                                    .frame(width: 64, alignment: .leading)
                                GeometryReader { geo in
                                    Capsule()
                                        .fill(m.id == best?.id ? TeslaTheme.charging : m.id == worst?.id ? TeslaTheme.climateHot : TeslaTheme.series[0])
                                        .frame(width: max(6, geo.size.width * (m.whPerKm ?? 0) / top))
                                }
                                .frame(height: 8)
                                Text(fmt(m.whPerKm.map(efficiencyValue), digits: 0))
                                    .frame(width: 40, alignment: .trailing)
                                Group {
                                    if let c = change(m, previous(m)) {
                                        Text(String(format: "%+.0f%%", c))
                                            .foregroundStyle(c <= 0 ? TeslaTheme.charging : TeslaTheme.climateHot)
                                    } else {
                                        Text("–").foregroundStyle(TeslaTheme.tertiary)
                                    }
                                }
                                .frame(width: 48, alignment: .trailing)
                            }
                            .font(.system(size: 13).monospacedDigit())
                        }
                    }

                    Text("\(efficiencyUnit()) per month, and the change from the month before. Lower is better. Cold months use more for heating and a cold battery.")
                        .font(.caption2)
                        .foregroundStyle(TeslaTheme.tertiary)
                }
            }
        }
    }
}

private struct ChangeLabel: View {
    let percent: Double
    let against: String

    var body: some View {
        let less = percent <= 0
        Label {
            Text(less
                 ? String(format: NSLocalizedString("%.0f%% less than %@", comment: "Energy use compared with another month"), -percent, against)
                 : String(format: NSLocalizedString("%.0f%% more than %@", comment: "Energy use compared with another month"), percent, against))
        } icon: {
            Image(systemName: less ? "arrow.down.right" : "arrow.up.right")
        }
        .font(.footnote)
        .foregroundStyle(less ? TeslaTheme.charging : TeslaTheme.climateHot)
    }
}
