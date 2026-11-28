//
//  ModernChargingCostView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import SwiftUI
import Charts
import RestAPI
import CoreLocation

struct ModernChargingCostView: View {
    @Binding var token: String
    @Binding var refreshToken: String
    @Binding var serverUrl: String
    @Binding var car: RestAPI.Car?

    @AppStorage(ChargingPrices.Key.homeMode) private var homeMode = ChargingPrices.Default.homeMode
    @AppStorage(ChargingPrices.Key.homeFixed) private var homeFixed = ChargingPrices.Default.homeFixed
    @AppStorage(ChargingPrices.Key.norgespris) private var norgespris = ChargingPrices.Default.norgespris
    @AppStorage(ChargingPrices.Key.markup) private var markup = ChargingPrices.Default.markup
    @AppStorage(ChargingPrices.Key.addGrid) private var addGrid = false
    @AppStorage(ChargingPrices.Key.gridEnergy) private var gridEnergy = ChargingPrices.Default.gridEnergy
    @AppStorage(ChargingPrices.Key.taxes) private var taxes = ChargingPrices.Default.taxes
    @AppStorage(ChargingPrices.Key.subscription) private var subscription = ChargingPrices.Default.subscription
    @AppStorage(ChargingPrices.Key.publicAC) private var publicACPrice = ChargingPrices.Default.publicAC
    @AppStorage(ChargingPrices.Key.dc) private var dcPrice = ChargingPrices.Default.dc
    @AppStorage("cost.petrolPrice") private var petrolPrice = 21.0
    @AppStorage("cost.petrolUse") private var petrolUse = 6.5
    @AppStorage(ChargingPrices.Key.homeLat) private var homeLat = 0.0
    @AppStorage(ChargingPrices.Key.homeLon) private var homeLon = 0.0
    @AppStorage(HomeCharger.key) private var homeCharger = HomeCharger.auto.rawValue

    @State private var sessions: [CRMChargeHistory] = []
    @State private var trips: [CRMTrip] = []
    @State private var loading = true
    @State private var failed = false
    @State private var period: Period = .days90
    @State private var showPrices = false
    @State private var showAll = false

    private var session: SessionBindings {
        SessionBindings(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car)
    }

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
        var bucket: Calendar.Component { self == .days30 ? .weekOfYear : .month }
    }

    enum Kind: String, CaseIterable {
        case home, publicAC, dc
        var label: String {
            switch self {
            case .home: return NSLocalizedString("Home", comment: "")
            case .publicAC: return NSLocalizedString("Public AC", comment: "")
            case .dc: return NSLocalizedString("Rapid (CHAdeMO)", comment: "")
            }
        }
        var color: Color {
            switch self {
            case .home: return ModernTheme.series[0]
            case .publicAC: return ModernTheme.series[1]
            case .dc: return ModernTheme.series[2]
            }
        }
    }

    struct PricedSession: Identifiable {
        let id: String
        let date: Date
        let kind: Kind
        let packKWh: Double
        let gridKWh: Double
        let cost: Double
        let minutes: Int
    }

    // MARK: Pricing

    private var currency: String { Locale.current.currency?.identifier ?? "NOK" }
    private var hasHome: Bool { homeLat != 0 || homeLon != 0 }

    private func kind(of s: CRMChargeHistory) -> Kind {
        if s.isQuick { return .dc }
        guard hasHome else { return .home }
        guard let lat = s.latitude, let lon = s.longitude, lat != 0 || lon != 0 else { return .home }
        let d = CLLocation(latitude: lat, longitude: lon).distance(from: CLLocation(latitude: homeLat, longitude: homeLon))
        return d <= 300 ? .home : .publicAC
    }

    private func price(_ k: Kind) -> Double {
        switch k {
        case .home: return homePerKWh
        case .publicAC: return publicACPrice
        case .dc: return dcPrice
        }
    }

    private var homePerKWh: Double {
        ChargingPrices.homePerKWh(mode: homeMode, fixed: homeFixed, norgespris: norgespris, markup: markup,
                                  addGrid: addGrid, grid: gridEnergy, taxes: taxes)
    }

    private func subscriptionCost(_ list: [PricedSession]) -> (months: Int, cost: Double) {
        guard homeMode == 0, subscription > 0 else { return (0, 0) }
        let cal = Calendar.current
        let months = Set(list.filter { $0.kind == .home }.map { cal.dateComponents([.year, .month], from: $0.date) })
        return (months.count, Double(months.count) * subscription)
    }

    private var priced: [PricedSession] {
        sessions.compactMap { s in
            guard let kwh = s.addedKWh, kwh > 0.1 else { return nil }
            let k = kind(of: s)
            let grid = kwh * ChargingPrices.lossFactor(k == .dc ? .dc : .home)
            return PricedSession(id: "\(s.id ?? 0)-\(s.startTime.timeIntervalSince1970)", date: s.startTime, kind: k,
                                 packKWh: kwh, gridKWh: grid, cost: grid * price(k), minutes: s.minutes)
        }
    }

    private func money(_ v: Double) -> String {
        v.formatted(.currency(code: currency).precision(.fractionLength(v >= 100 ? 0 : 2)))
    }

    // MARK: Body

    var body: some View {
        let list = priced
        let sub = subscriptionCost(list)
        let totalCost = list.reduce(0) { $0 + $1.cost } + sub.cost
        let totalKWh = list.reduce(0) { $0 + $1.gridKWh }
        let km = TripTotals(trips).km

        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases) { p in Text(p.title).tag(p) }
                }
                .pickerStyle(.segmented)

                if loading {
                    ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.vertical, 40)
                } else if failed {
                    ModernCard {
                        Label("Could not load charging history. Pull to try again.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(ModernTheme.statusSerious)
                    }
                } else if list.isEmpty {
                    ModernCard {
                        Text("No charging sessions with energy data in this period.")
                            .foregroundStyle(ModernTheme.secondary)
                    }
                } else {
                    summarySection(list, totalCost: totalCost, totalKWh: totalKWh, km: km)
                    petrolSection(totalCost: totalCost, km: km)
                    chartSection(list)
                    breakdownSection(list, totalCost: totalCost, subscription: sub)
                    tableSection(list)
                }
                pricesSection
                Text("Energy is worked out from the battery's GIDs, plus about 12% charging losses on AC and 7% on rapid chargers. Your own prices are stored only on this phone.")
                    .font(.caption2)
                    .foregroundStyle(ModernTheme.tertiary)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(ModernTheme.background.ignoresSafeArea())
        .navigationTitle(Text("Charging costs"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: period) { await load() }
    }

    // MARK: Sections

    private func summarySection(_ list: [PricedSession], totalCost: Double, totalKWh: Double, km: Double) -> some View {
        let per100: String = km > 10
            ? money(totalCost / distanceValue(km) * 100)
            : "–"
        return ModernCard {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(money(totalCost))
                        .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                    Text(String(format: NSLocalizedString("Spent on %d charging sessions", comment: ""), list.count))
                        .font(.subheadline).foregroundStyle(ModernTheme.secondary)
                }
                HStack(alignment: .top) {
                    ModernMetric(value: String(format: "%.0f kWh", totalKWh), caption: "From the grid")
                    ModernMetric(value: totalKWh > 0 ? money(totalCost / totalKWh) : "–", caption: "Average per kWh")
                    ModernMetric(value: per100, caption: usingMile() ? "Per 100 mi" : "Per 100 km")
                }
            }
        }
    }

    private func petrolSection(totalCost: Double, km: Double) -> some View {
        let petrolCost = km / 100 * petrolUse * petrolPrice
        let saved = petrolCost - totalCost
        return Group {
            if km > 10 {
                ModernCard {
                    HStack(spacing: 14) {
                        Image(systemName: "fuelpump")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(saved >= 0 ? ModernTheme.statusGood : ModernTheme.statusSerious)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(saved >= 0
                                 ? String(format: NSLocalizedString("You saved about %@", comment: ""), money(saved))
                                 : String(format: NSLocalizedString("A petrol car would have been %@ cheaper", comment: ""), money(-saved)))
                                .font(.headline)
                            Text(String(format: NSLocalizedString("vs. %@ in petrol for %.0f %@ at %.1f l/100 km", comment: ""),
                                        money(petrolCost), distanceValue(km), distanceUnit(), petrolUse))
                                .font(.caption)
                                .foregroundStyle(ModernTheme.secondary)
                        }
                    }
                }
            }
        }
    }

    private struct KindRow: Identifiable {
        let kind: Kind
        let cost: Double
        let kwh: Double
        let count: Int
        var id: String { kind.rawValue }
    }

    private struct Bucket: Identifiable {
        let id: String
        let start: Date
        let kind: Kind
        let cost: Double
    }

    private func chartSection(_ list: [PricedSession]) -> some View {
        let cal = Calendar.current
        var sums: [String: Bucket] = [:]
        for s in list {
            let start = cal.dateInterval(of: period.bucket, for: s.date)?.start ?? s.date
            let key = "\(start.timeIntervalSince1970)-\(s.kind.rawValue)"
            let old = sums[key]?.cost ?? 0
            sums[key] = Bucket(id: key, start: start, kind: s.kind, cost: old + s.cost)
        }
        let buckets = sums.values.sorted { $0.start < $1.start }
        let kinds = Kind.allCases.filter { k in list.contains { $0.kind == k } }

        return VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: period == .days30 ? "Cost per week" : "Cost per month")
            ModernCard {
                VStack(alignment: .leading, spacing: 10) {
                    Chart(buckets) { b in
                        BarMark(x: .value("Period", b.start, unit: period.bucket),
                                y: .value("Cost", b.cost))
                            .foregroundStyle(by: .value("Type", b.kind.label))
                            .cornerRadius(3)
                    }
                    .chartForegroundStyleScale(domain: kinds.map(\.label), range: kinds.map(\.color))
                    .chartLegend(.hidden)
                    .chartYAxis {
                        AxisMarks { v in
                            AxisGridLine().foregroundStyle(ModernTheme.hairline)
                            AxisValueLabel { Text(money(v.as(Double.self) ?? 0)) }
                        }
                    }
                    .frame(height: 200)
                    HStack(spacing: 14) {
                        ForEach(kinds, id: \.self) { k in
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 2).fill(k.color).frame(width: 10, height: 10)
                                Text(k.label).font(.caption).foregroundStyle(ModernTheme.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private func breakdownSection(_ list: [PricedSession], totalCost: Double, subscription sub: (months: Int, cost: Double)) -> some View {
        let rows: [KindRow] = Kind.allCases.compactMap { k in
            let part = list.filter { $0.kind == k }
            guard !part.isEmpty else { return nil }
            return KindRow(kind: k, cost: part.reduce(0) { $0 + $1.cost }, kwh: part.reduce(0) { $0 + $1.gridKWh }, count: part.count)
        }
        return VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Where you charge")
            ModernCard {
                VStack(alignment: .leading, spacing: 12) {
                    ShareBar(parts: rows.map { ShareBar.Part(id: $0.kind.rawValue, value: $0.cost, color: $0.kind.color) })
                    ForEach(rows) { r in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2).fill(r.kind.color).frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.kind.label).font(.subheadline)
                                Text(String(format: NSLocalizedString("%d sessions · %.0f kWh · %@/kWh", comment: ""),
                                            r.count, r.kwh, money(price(r.kind))))
                                    .font(.caption).foregroundStyle(ModernTheme.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(money(r.cost)).font(.subheadline.monospacedDigit())
                                Text("\(Int((r.cost / max(totalCost, 0.01) * 100).rounded()))%")
                                    .font(.caption.monospacedDigit()).foregroundStyle(ModernTheme.secondary)
                            }
                        }
                    }
                    if sub.cost > 0 {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2).fill(ModernTheme.series[3]).frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Elaway subscription").font(.subheadline)
                                Text(String(format: NSLocalizedString("%d month(s) × %@", comment: ""), sub.months, money(subscription)))
                                    .font(.caption).foregroundStyle(ModernTheme.secondary)
                            }
                            Spacer()
                            Text(money(sub.cost)).font(.subheadline.monospacedDigit())
                        }
                    }
                    if !hasHome {
                        Text("Set your home location under Prices to tell home charging apart from public AC.")
                            .font(.caption).foregroundStyle(ModernTheme.tertiary)
                    }
                }
            }
        }
    }

    private func tableSection(_ list: [PricedSession]) -> some View {
        let sorted = list.sorted { $0.date > $1.date }
        let shown = showAll ? sorted : Array(sorted.prefix(15))
        return VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Sessions")
            ModernCard(padding: 0) {
                VStack(spacing: 0) {
                    HStack {
                        Text("Date").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Type").frame(width: 70, alignment: .leading)
                        Text("kWh").frame(width: 50, alignment: .trailing)
                        Text("Cost").frame(width: 80, alignment: .trailing)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ModernTheme.tertiary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    ForEach(shown) { s in
                        Divider().overlay(ModernTheme.hairline)
                        HStack {
                            Text(s.date.formatted(date: .abbreviated, time: .shortened))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                Circle().fill(s.kind.color).frame(width: 7, height: 7)
                                Text(s.kind == .dc ? "DC" : (s.kind == .home ? NSLocalizedString("Home", comment: "") : "AC"))
                            }
                            .frame(width: 70, alignment: .leading)
                            Text(String(format: "%.1f", s.gridKWh)).frame(width: 50, alignment: .trailing)
                            Text(money(s.cost)).frame(width: 80, alignment: .trailing)
                        }
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    }
                    if sorted.count > 15 {
                        Divider().overlay(ModernTheme.hairline)
                        Button(showAll
                               ? NSLocalizedString("Show fewer", comment: "")
                               : String(format: NSLocalizedString("Show all %d sessions", comment: ""), sorted.count)) {
                            showAll.toggle()
                        }
                        .font(.caption.weight(.semibold))
                        .padding(12)
                    }
                }
            }
        }
    }

    private var pricesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Prices")
            ModernCard {
                VStack(alignment: .leading, spacing: 12) {
                    homePricing
                    Divider().overlay(ModernTheme.hairline)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Home charger").font(.subheadline)
                            Text("For the finish time until the app has measured how fast the car charges")
                                .font(.caption).foregroundStyle(ModernTheme.secondary)
                        }
                        Spacer()
                        Picker("Home charger", selection: $homeCharger) {
                            ForEach(HomeCharger.allCases) { c in Text(c.title).tag(c.rawValue) }
                        }
                        .pickerStyle(.menu)
                        .tint(.white)
                    }
                    Divider().overlay(ModernTheme.hairline)
                    priceField("Public AC, per kWh", value: $publicACPrice)
                    priceField("Rapid CHAdeMO, per kWh", value: $dcPrice)
                    Divider().overlay(ModernTheme.hairline)
                    priceField("Petrol, per litre", value: $petrolPrice)
                    priceField("Petrol car use, l/100 km", value: $petrolUse, isMoney: false)
                    Divider().overlay(ModernTheme.hairline)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Home location").font(.subheadline)
                            (hasHome ? Text("Set – AC charging within 300 m counts as home") : Text("Not set – all AC charging counts as home"))
                                .font(.caption).foregroundStyle(ModernTheme.secondary)
                        }
                        Spacer()
                        Button(hasHome ? NSLocalizedString("Update", comment: "") : NSLocalizedString("Use car's location", comment: "")) {
                            if let lat = Double(car?.location.lat ?? ""), let lon = Double(car?.location.lon ?? "") {
                                homeLat = lat
                                homeLon = lon
                                Haptics.success()
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }
                }
            }
        }
    }

    private var homePricing: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Home charging", selection: $homeMode) {
                Text("Norgespris + Elaway").tag(0)
                Text("Fixed price").tag(1)
            }
            .pickerStyle(.segmented)
            if homeMode == 1 {
                priceField("Home, per kWh", value: $homeFixed)
            } else {
                priceField("Norgespris incl. VAT, per kWh", value: $norgespris)
                priceField("Elaway markup, per kWh", value: $markup)
                Toggle(isOn: $addGrid) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Add grid rent and taxes").font(.subheadline)
                        Text("Turn on only if your Elaway price doesn't already include them")
                            .font(.caption).foregroundStyle(ModernTheme.secondary)
                    }
                }
                .tint(ModernTheme.active)
                if addGrid {
                    priceField("Grid rent (energiledd), per kWh", value: $gridEnergy)
                    priceField("Elavgift + Enova incl. VAT, per kWh", value: $taxes)
                }
                priceField("Elaway subscription, per month", value: $subscription)
                HStack {
                    Text("Home price").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(String(format: NSLocalizedString("%@ per kWh", comment: ""), money(homePerKWh)))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                Text("Norgespris is 40 øre/kWh + 25% VAT (50 øre) in 2026; without VAT in Nord-Norge. Your housing association sets the Elaway markup – it's shown in the Elaway app and on your invoice.")
                    .font(.caption)
                    .foregroundStyle(ModernTheme.secondary)
            }
        }
    }

    private func priceField(_ title: LocalizedStringKey, value: Binding<Double>, isMoney: Bool = true) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            TextField("0", value: value, format: .number.precision(.fractionLength(0...2)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.subheadline.monospacedDigit())
                .frame(width: 80)
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(ModernTheme.surfaceRaised))
            if isMoney {
                Text(currency).font(.caption).foregroundStyle(ModernTheme.secondary).frame(width: 36, alignment: .leading)
            } else {
                Spacer().frame(width: 36)
            }
        }
    }

    // MARK: Loading

    private func load() async {
        guard let vin = car?.vin else { return }
        loading = sessions.isEmpty
        failed = false
        do {
            sessions = try await ProbeLoader.chargeSessions(session, vin: vin, since: period.since, maxPages: 10)
            trips = try await ProbeLoader.trips(session, vin: vin, since: period.since, maxPages: 10).trips
        } catch {
            failed = sessions.isEmpty
        }
        loading = false
    }
}
