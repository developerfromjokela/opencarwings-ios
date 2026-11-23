//
//  TeslaInsightsView.swift
//  OpenCARWINGS
//
//  Driving insights from the CARWINGS probe data: lifetime totals, efficiency
//  and a month-by-month chart.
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
    @State private var loading = true
    @State private var failed = false

    private enum ChartMetric: String, CaseIterable, Identifiable {
        case distance, efficiency, trips
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .distance: return "Distance"
            case .efficiency: return "Efficiency"
            case .trips: return "Trips"
            }
        }
    }
    @State private var metric: ChartMetric = .distance

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if loading && lifetime == nil && months.isEmpty {
                    ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 80)
                } else if lifetime == nil && months.isEmpty {
                    emptyState
                } else {
                    if let lifetime { lifetimeSection(lifetime) }
                    if !months.isEmpty { monthlySection }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(TeslaTheme.background.ignoresSafeArea())
        .navigationTitle(Text("Insights"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 40, weight: .ultraLight))
            Text("No driving data yet")
                .font(.headline)
            Text(failed
                 ? "Could not load insights from the server. Pull down to try again."
                 : "Insights appear once the car has uploaded probe (CARWINGS driving) data.")
                .font(.footnote)
                .foregroundStyle(TeslaTheme.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
        .padding(.horizontal, 24)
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
                            .font(.system(size: 44, weight: .thin, design: .rounded))
                            .monospacedDigit()
                        Text("Average consumption")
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

    private struct MonthPoint: Identifiable {
        let id: Date
        let value: Double
    }

    private var monthPoints: [MonthPoint] {
        months
            .sorted { $0.start < $1.start }
            .suffix(12)
            .compactMap { m in
                switch metric {
                case .distance:
                    return MonthPoint(id: m.start, value: usingMile() ? (m.distance ?? 0) / 1.609344 : (m.distance ?? 0))
                case .trips:
                    return MonthPoint(id: m.start, value: Double(m.tripCount ?? 0))
                case .efficiency:
                    guard let d = m.distance, d > 1, let wh = m.consumedTotalWh else { return nil }
                    let perKm = wh / d
                    return MonthPoint(id: m.start, value: usingMile() ? perKm * 1.609344 : perKm)
                }
            }
    }

    private var monthlySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TeslaSectionTitle(text: "By month")
            TeslaCard {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("", selection: $metric) {
                        ForEach(ChartMetric.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Chart(monthPoints) { p in
                        BarMark(
                            x: .value("Month", p.id, unit: .month),
                            y: .value("Value", p.value)
                        )
                        .foregroundStyle(metric == .efficiency ? TeslaTheme.charging.gradient : TeslaTheme.active.gradient)
                        .cornerRadius(4)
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
                    .animation(.easeInOut, value: metric)

                    Text(chartCaption)
                        .font(.caption)
                        .foregroundStyle(TeslaTheme.secondary)
                }
            }

            if let latest = months.max(by: { $0.start < $1.start }) {
                monthCard(latest)
            }
        }
    }

    private var chartCaption: String {
        switch metric {
        case .distance: return usingMile() ? NSLocalizedString("Miles per month", comment: "") : NSLocalizedString("Kilometres per month", comment: "")
        case .efficiency: return efficiencyUnit() + " " + NSLocalizedString("per month", comment: "")
        case .trips: return NSLocalizedString("Trips per month", comment: "")
        }
    }

    private func monthCard(_ m: CRMMonthly) -> some View {
        TeslaCard {
            VStack(alignment: .leading, spacing: 16) {
                Text(m.start.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
                HStack {
                    TeslaMetric(value: fmtDistance(m.distance, digits: 0), caption: "Driven", icon: "road.lanes")
                    TeslaMetric(value: "\(m.tripCount ?? 0)", caption: "Trips", icon: "point.topleft.down.to.point.bottomright.curvepath")
                }
                HStack {
                    TeslaMetric(value: String(format: "%.1f kWh", (m.consumedTotalWh ?? 0) / 1000), caption: "Energy used", icon: "bolt")
                    TeslaMetric(value: String(format: "%.1f kWh", (m.regenTotalWh ?? 0) / 1000), caption: "Regenerated", icon: "leaf")
                }
                HStack {
                    TeslaMetric(value: fmtHHMM(m.driveTime), caption: "Time driving", icon: "steeringwheel")
                    TeslaMetric(value: formatSpeed(m.averageSpeed, digits: 0), caption: "Average speed", icon: "speedometer")
                }
            }
        }
    }

    // MARK: Loading

    private func load() async {
        guard let vin = car?.vin else { return }
        loading = true
        failed = false
        let session = SessionBindings(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car)
        do {
            lifetime = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).probe.lifetime.get).value
            }
        } catch {
            print("Lifetime stats unavailable: \(error)")
            failed = true
        }
        do {
            months = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).probe.monthly.get(page: nil, pageSize: 24)).value.results
            }
        } catch {
            print("Monthly stats unavailable: \(error)")
        }
        loading = false
    }
}
