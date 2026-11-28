//
//  ModernServiceView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import SwiftUI
import Charts
import RestAPI
import Get

struct ModernServiceView: View {
    @Binding var token: String
    @Binding var refreshToken: String
    @Binding var serverUrl: String
    @Binding var car: RestAPI.Car?

    @State private var trips: [CRMTrip] = []
    @State private var latest: CRMLatest? = nil
    @State private var troubleHistory: [CRMTroubleRecord] = []
    @State private var absEvents: [CRMABSHistoryRecord] = []
    @State private var absCount = 0
    @State private var loading = true
    @StateObject private var serviceStatus = ServiceStatus()

    @State private var batteryMetric: BatteryMetric = .soh

    private var session: SessionBindings {
        SessionBindings(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car)
    }

    private enum BatteryMetric: String, CaseIterable, Identifiable {
        case soh, resistance, cellSpread
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .soh: return "SOH"
            case .resistance: return "Resistance"
            case .cellSpread: return "Cell spread"
            }
        }
    }

    private var latestTrip: CRMTrip? { trips.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                statusSection
                if ServiceStatus.pageURL != nil { operatorSection }
                tyreSection
                batterySection
                faultSection
                absSection
                deviceSection
                if car?.tcuType == .ficosa2016 {
                    NavigationLink {
                        VehicleHealthView(car: $car, tripTyres: tripTyres)
                    } label: {
                        HStack {
                            Image(systemName: "car.top.frontleft.arrowtriangle.right")
                                .font(.system(size: 18, weight: .light))
                            Text("Vehicle health report")
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(ModernTheme.tertiary)
                        }
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ModernTheme.surface))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(ModernTheme.background.ignoresSafeArea())
        .navigationTitle(Text("Service"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await load()
            await serviceStatus.refresh()
        }
        .task { await load() }
        .task { await serviceStatus.refresh() }
    }

    // MARK: Status

    private var liveCodes: [DTC_Code] {
        (car?.vehHealth?.dtcLong ?? []) + (car?.vehHealth?.dtcShort ?? [])
    }

    private var statusSection: some View {
        let health = car?.vehHealth
        return VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Status")
            VStack(spacing: 0) {
                if car?.tcuType == .ficosa2016 {
                    StatusRow(level: maintenanceStatus.level, title: "Maintenance", detail: maintenanceStatus.detail)
                    Divider().overlay(ModernTheme.hairline).padding(.leading, 52)
                    StatusRow(level: tyreStatus.level, title: "Tyre pressure warning", detail: tyreStatus.detail)
                    Divider().overlay(ModernTheme.hairline).padding(.leading, 52)
                }
                StatusRow(level: liveCodes.isEmpty ? .good : .serious,
                          title: "Fault codes",
                          detail: liveCodes.isEmpty ? "None reported" : LocalizedStringKey("\(liveCodes.count) active"))
                Divider().overlay(ModernTheme.hairline).padding(.leading, 52)
                StatusRow(level: sohLevel, title: "Battery health",
                          detail: LocalizedStringKey(fmtPercent(car?.evInfo.soh)))
                Divider().overlay(ModernTheme.hairline).padding(.leading, 52)
                StatusRow(level: connectionLevel, title: "Connection",
                          detail: LocalizedStringKey(relativeTime(car?.lastConnection) ?? "–"))
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ModernTheme.surface))
        }
    }

    // Our servers and the car's connection, from the public status page
    private var operatorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Service status")
            VStack(spacing: 0) {
                if let incident = serviceStatus.incident, !incident.isEmpty {
                    StatusRow(level: .warning, title: LocalizedStringKey(incident), detail: "")
                    Divider().overlay(ModernTheme.hairline).padding(.leading, 52)
                }
                if serviceStatus.failed && serviceStatus.services.isEmpty {
                    StatusRow(level: .unknown, title: "Status page unavailable", detail: "")
                    Divider().overlay(ModernTheme.hairline).padding(.leading, 52)
                }
                ForEach(serviceStatus.services) { service in
                    StatusRow(level: level(service.state), title: LocalizedStringKey(service.name), detail: detail(service.state))
                    Divider().overlay(ModernTheme.hairline).padding(.leading, 52)
                }
                if let url = ServiceStatus.pageURL {
                    NavigationLink {
                        StatusPageView(url: url)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 18))
                                .frame(width: 24)
                            Text("Open the status page").font(.system(size: 15, weight: .medium))
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(ModernTheme.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                }
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ModernTheme.surface))
        }
    }

    private func level(_ state: ServiceStatus.Service.State) -> StatusRow.Level {
        switch state {
        case .up: return .good
        case .down: return .serious
        case .pending, .maintenance: return .warning
        case .unknown: return .unknown
        }
    }

    private func detail(_ state: ServiceStatus.Service.State) -> LocalizedStringKey {
        switch state {
        case .up: return "Working"
        case .down: return "Down"
        case .pending: return "Checking"
        case .maintenance: return "Maintenance"
        case .unknown: return "Unknown"
        }
    }

    private var maintenanceStatus: (level: StatusRow.Level, detail: LocalizedStringKey) {
        switch car?.vehHealth?.isMaintenanceAlert {
        case true?: return (.warning, "Service due")
        case false?: return (.good, "No reminder")
        case nil: return (.unknown, "No data")
        }
    }

    // A missing value is not the same as the light being off
    private var tyreStatus: (level: StatusRow.Level, detail: LocalizedStringKey) {
        let light = car?.vehHealth?.isTpmsLight
        if light == true { return (.warning, "Light on") }
        if tyreSpread > 20 { return (.warning, "Pressures differ") }
        if light == nil { return (.unknown, "No data") }
        return (.good, "Off")
    }

    private var sohLevel: StatusRow.Level {
        guard let soh = car?.evInfo.soh, soh > 0 else { return .unknown }
        if soh >= 80 { return .good }
        if soh >= 70 { return .warning }
        return .serious
    }

    private var connectionLevel: StatusRow.Level {
        guard let last = car?.lastConnection else { return .unknown }
        let hours = Date().timeIntervalSince(last) / 3600
        if hours < 24 { return .good }
        if hours < 24 * 7 { return .warning }
        return .serious
    }

    // MARK: Tyres

    private var tyreUnit: String {
        usingMile() ? NSLocalizedString("PSI", comment: "") : NSLocalizedString("Bar", comment: "")
    }

    private func tyreValue(kpa: Double) -> Double { usingMile() ? kpa * 0.1450377377 : kpa / 100 }

    private var healthTyres: [Double]? {
        if let h = car?.vehHealth, let fl = h.tpmsFl, let fr = h.tpmsFr, let rl = h.tpmsRl, let rr = h.tpmsRr,
           fl + fr + rl + rr > 0 {
            return [fl, fr, rl, rr]
        }
        return nil
    }

    private var tripTyres: TripTyres? {
        guard let t = trips.first(where: { $0.tyresKpa != nil }), let kpa = t.tyresKpa else { return nil }
        return TripTyres(kpa: kpa, date: t.startTs)
    }

    private var currentTyres: [Double]? { healthTyres ?? tripTyres?.kpa }

    // Wheels with no reading are left out
    private var tyreSpread: Double {
        let heard = (currentTyres ?? []).filter { $0 > 0 }
        return (heard.max() ?? 0) - (heard.min() ?? 0)
    }

    private struct TyrePoint: Identifiable {
        let id: String
        let date: Date
        let wheel: String
        let value: Double
    }

    private var wheelNames: [String] {
        [NSLocalizedString("Front left", comment: ""), NSLocalizedString("Front right", comment: ""),
         NSLocalizedString("Rear left", comment: ""), NSLocalizedString("Rear right", comment: "")]
    }

    private var tyrePoints: [TyrePoint] {
        let names = wheelNames
        var out: [TyrePoint] = []
        for t in trips.reversed() {
            guard let kpa = t.tyresKpa else { continue }
            for (i, v) in kpa.enumerated() where v > 0 {
                out.append(TyrePoint(id: "\(t.id ?? 0)-\(i)", date: t.startTs, wheel: names[i],
                                     value: tyreValue(kpa: v)))
            }
        }
        return out
    }

    @ViewBuilder
    private var tyreSection: some View {
        if currentTyres != nil || car?.tcuType != .continental2012 {
            let tyres = currentTyres ?? [0, 0, 0, 0]
            let names = wheelNames
            let spread = tyreSpread
            VStack(alignment: .leading, spacing: 10) {
                ModernSectionTitle(text: "Tyres")
                ModernCard {
                    VStack(alignment: .leading, spacing: 16) {
                        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                            GridRow {
                                tyreCell(names[0], tyres[0])
                                tyreCell(names[1], tyres[1])
                            }
                            GridRow {
                                tyreCell(names[2], tyres[2])
                                tyreCell(names[3], tyres[3])
                            }
                        }
                        if currentTyres == nil {
                            Text("No tyre sensor detected. Detected sensors will display here.")
                                .font(.footnote)
                                .foregroundStyle(ModernTheme.secondary)
                        } else if healthTyres == nil, let date = tripTyres?.date {
                            Text("From the last trip, \(DateUtils.formatToLocalDate(date) ?? "")")
                                .font(.footnote)
                                .foregroundStyle(ModernTheme.secondary)
                        }
                        if spread > 20 {
                            Label("Pressures differ by \(convertTirePressure(valueKpa: spread)). Check the tyres when cold.",
                                  systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(ModernTheme.statusWarning)
                        }
                        let points = tyrePoints
                        if Set(points.map(\.date)).count >= 3 {
                            Text("Pressure over recent trips").font(.subheadline.weight(.medium))
                            Chart(points) { p in
                                LineMark(x: .value("Date", p.date), y: .value(tyreUnit, p.value))
                                    .foregroundStyle(by: .value("Wheel", p.wheel))
                                    .lineStyle(StrokeStyle(lineWidth: 2))
                            }
                            .chartForegroundStyleScale(domain: names, range: Array(ModernTheme.series.prefix(4)))
                            .chartLegend(position: .bottom, alignment: .leading)
                            .chartYScale(domain: .automatic(includesZero: false))
                            .chartYAxisLabel(tyreUnit, position: .leading)
                            .chartYAxis {
                                AxisMarks(position: .leading) { _ in
                                    AxisGridLine().foregroundStyle(ModernTheme.hairline)
                                    AxisValueLabel()
                                }
                            }
                            .frame(height: 180)
                        }
                    }
                }
                sensorCheck
            }
        }
    }

    // MARK: Tyre sensors

    private enum SensorState {
        case heard
        case missed(trips: Int, lastHeard: Date)
        case never(trips: Int)
    }

    private var sensorStates: [SensorState]? {
        let recorded = trips.compactMap { t in t.tyreSignal.map { (date: t.startTs, signal: $0) } }
        guard !recorded.isEmpty else { return nil }
        return (0..<4).map { wheel in
            guard let index = recorded.firstIndex(where: { $0.signal[wheel] }) else {
                return .never(trips: recorded.count)
            }
            return index == 0 ? .heard : .missed(trips: index, lastHeard: recorded[index].date)
        }
    }

    @ViewBuilder
    private var sensorCheck: some View {
        if let states = sensorStates {
            let names = wheelNames
            VStack(alignment: .leading, spacing: 10) {
                ModernSectionTitle(text: "Sensor check")
                VStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { i in
                        sensorRow(names[i], states[i])
                        if i < 3 {
                            Divider().overlay(ModernTheme.hairline).padding(.leading, 52)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ModernTheme.surface))
                Text("Based on the tyre sensor signal the car records with each trip.")
                    .font(.footnote)
                    .foregroundStyle(ModernTheme.secondary)
            }
            .padding(.top, 14)
        }
    }

    private func sensorRow(_ name: String, _ state: SensorState) -> some View {
        switch state {
        case .heard:
            return StatusRow(level: .good, title: LocalizedStringKey(name), detail: "Heard on the last trip")
        case let .missed(count, last):
            let when = relativeTime(last) ?? ""
            return StatusRow(level: .warning, title: LocalizedStringKey(name),
                             detail: "Not heard on the last \(count) trips, last \(when)")
        case let .never(count):
            return StatusRow(level: .serious, title: LocalizedStringKey(name),
                             detail: "Not heard in \(count) trips")
        }
    }

    private func tyreCell(_ name: String, _ kpa: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(ModernTheme.secondary)
            Text(kpa > 0 ? convertTirePressure(valueKpa: kpa) : "–")
                .font(.system(size: 22, weight: .medium, design: .rounded))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(ModernTheme.surfaceRaised))
    }

    // MARK: Battery

    private struct BatteryPoint: Identifiable {
        let id: Date
        let value: Double
    }

    private var batteryPoints: [BatteryPoint] {
        trips.reversed().compactMap { t in
            switch batteryMetric {
            case .soh:
                guard let v = t.sohEnd ?? t.sohStart, v > 0, v <= 100 else { return nil }
                return BatteryPoint(id: t.startTs, value: Double(v))
            case .resistance:
                guard let v = t.bdaResistanceEnd, v > 0 else { return nil }
                return BatteryPoint(id: t.startTs, value: Double(v))
            case .cellSpread:
                guard let hi = t.bdaMaxCellVoltStart, let lo = t.bdaMinCellVoltStart, hi > 0, lo > 0, hi >= lo else { return nil }
                return BatteryPoint(id: t.startTs, value: (hi - lo) * 1000)
            }
        }
    }

    private var batteryCaption: String {
        switch batteryMetric {
        case .soh: return NSLocalizedString("State of health (%) reported at the end of each trip.", comment: "")
        case .resistance: return NSLocalizedString("Internal resistance (Hx, %). Falling values usually mean an ageing pack.", comment: "")
        case .cellSpread: return NSLocalizedString("Difference between the highest and lowest cell voltage (mV). A growing gap can point to a weak cell.", comment: "")
        }
    }

    private var batterySection: some View {
        let t = trips.first { $0.bdaNumberQcCharges != nil || $0.bda2CapacityBarsEnd != nil }
        let spread: Double? = {
            guard let hi = latestTrip?.bdaMaxCellVoltStart, let lo = latestTrip?.bdaMinCellVoltStart, hi > 0, lo > 0 else { return nil }
            return (hi - lo) * 1000
        }()
        return VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Battery")
            ModernCard {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        ModernMetric(value: fmtPercent(car?.evInfo.soh), caption: "State of health", icon: "heart")
                        ModernMetric(value: String(format: "%.1f kWh", car?.packKWh ?? 0), caption: "Usable capacity", icon: "battery.100")
                    }
                    HStack {
                        ModernMetric(value: fmtPercent(latestTrip?.bdaResistanceEnd), caption: "Resistance (Hx)", icon: "batteryblock.stack")
                        ModernMetric(value: spread.map { fmt($0, "mV", digits: 0) } ?? "–", caption: "Cell spread", icon: "chart.bar.xaxis")
                    }
                    HStack {
                        ModernMetric(value: fmt(t?.bdaNumberQcCharges), caption: "Quick charges", icon: "bolt.car")
                        ModernMetric(value: fmt(t?.bdaNumberAcCharges), caption: "AC charges", icon: "ev.plug.ac.type.2")
                    }
                    if let bars = t?.bda2CapacityBarsEnd ?? car?.evInfo.capBars {
                        CapacityBars(bars: bars)
                    }

                    Picker("Battery metric", selection: $batteryMetric) {
                        ForEach(BatteryMetric.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    let points = batteryPoints
                    if points.count >= 2 {
                        Chart(points) { p in
                            LineMark(x: .value("Date", p.id), y: .value("Value", p.value))
                                .foregroundStyle(ModernTheme.series[2])
                                .lineStyle(StrokeStyle(lineWidth: 2))
                                .interpolationMethod(.monotone)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .chartYAxis {
                            AxisMarks(position: .leading) { _ in
                                AxisGridLine().foregroundStyle(ModernTheme.hairline)
                                AxisValueLabel()
                            }
                        }
                        .frame(height: 160)
                        .animation(.easeInOut, value: batteryMetric)
                    } else if !loading {
                        Text("Not enough trip data for a trend yet.")
                            .font(.footnote)
                            .foregroundStyle(ModernTheme.secondary)
                    }
                    Text(batteryCaption)
                        .font(.caption2)
                        .foregroundStyle(ModernTheme.tertiary)
                }
            }
        }
    }

    // MARK: Fault codes

    private var faultSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Fault codes")
            VStack(alignment: .leading, spacing: 0) {
                if liveCodes.isEmpty {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.seal")
                            .foregroundStyle(ModernTheme.statusGood)
                        Text(car?.tcuType == .ficosa2016 ? "No active fault codes" : "Live fault codes need a Ficosa TCU")
                            .font(.subheadline)
                        Spacer()
                    }
                    .padding(14)
                }
                ForEach(liveCodes) { dtc in
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(ModernTheme.statusSerious)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dtc.ecuLabel ?? String(format: NSLocalizedString("ECU %04X", comment: "DTC Code ECU ID"), dtc.ecuId))
                                .font(.system(size: 15, weight: .medium))
                            Text(dtc.codeLabel).font(.caption).foregroundStyle(ModernTheme.secondary)
                        }
                        .textSelection(.enabled)
                        Spacer()
                    }
                    .padding(14)
                    Divider().overlay(ModernTheme.hairline)
                }
                if let ts = car?.vehHealth?.dtcTimestamp {
                    Text("Read \(relativeTime(ts) ?? "--")")
                        .font(.caption2)
                        .foregroundStyle(ModernTheme.tertiary)
                        .padding(14)
                }
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ModernTheme.surface))

            if !troubleHistory.isEmpty {
                ModernCard {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(troubleHistory.prefix(20).enumerated()), id: \.offset) { _, rec in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(rec.createdAt?.formatted(date: .abbreviated, time: .shortened) ?? "–")
                                        .font(.caption.weight(.semibold))
                                    Text(describe(.object(rec.data)))
                                        .font(.caption.monospaced())
                                        .foregroundStyle(ModernTheme.secondary)
                                        .textSelection(.enabled)
                                }
                                Divider().overlay(ModernTheme.hairline)
                            }
                        }
                        .padding(.top, 10)
                    } label: {
                        Text("Trouble record history (\(troubleHistory.count))")
                            .font(.subheadline.weight(.medium))
                    }
                    .tint(.white)
                }
            }
        }
    }

    // MARK: ABS

    private func roadTypeName(_ v: Int?) -> String {
        switch v {
        case 0: return NSLocalizedString("Highway", comment: "")
        case 1: return NSLocalizedString("Urban highway", comment: "")
        case 2: return NSLocalizedString("General road", comment: "")
        case 3: return NSLocalizedString("Toll road", comment: "")
        default: return NSLocalizedString("Unknown road", comment: "")
        }
    }

    @ViewBuilder
    private var absSection: some View {
        if !absEvents.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ModernSectionTitle(text: "ABS activations")
                VStack(spacing: 0) {
                    HStack {
                        ModernMetric(value: "\(absCount)", caption: "Recorded", icon: "exclamationmark.brakesignal")
                        ModernMetric(value: relativeTime(absEvents.first?.timestamp) ?? "–", caption: "Most recent", icon: "clock")
                    }
                    .padding(16)
                    ForEach(absEvents.prefix(5)) { e in
                        Divider().overlay(ModernTheme.hairline)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .font(.system(size: 15, weight: .medium))
                                Text(roadTypeName(e.roadType))
                                    .font(.caption)
                                    .foregroundStyle(ModernTheme.secondary)
                            }
                            Spacer()
                            Text("\(formatSpeed(e.vehicleSpeedStart, digits: 0)) → \(formatSpeed(e.vehicleSpeedEnd, digits: 0))")
                                .font(.subheadline.monospacedDigit())
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ModernTheme.surface))
            }
        }
    }

    // MARK: Device

    private var deviceSection: some View {
        let odometer = latest?.odometer ?? car?.odometer
        return VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Vehicle and TCU")
            VStack(spacing: 0) {
                DetailRow(title: "Model", value: car?.modelName ?? "–")
                DetailRow(title: "VIN", value: car?.vin ?? "–", selectable: true)
                DetailRow(title: "Odometer", value: fmtOdometer(odometer))
                DetailRow(title: "TCU", value: [car?.tcuModel, car?.tcuVer ?? car?.tcuVersion].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? "–")
                DetailRow(title: "TCU serial", value: car?.tcuSerial ?? "–", selectable: true)
                DetailRow(title: "Navigation software", value: car?.naviVersion ?? "–")
                DetailRow(title: "Map version", value: car?.mapVersion ?? "–")
                DetailRow(title: "Mobile network", value: [car?.carrier, car?.signalLevel.map { String(format: NSLocalizedString("signal %d", comment: ""), $0) }].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? "–")
                DetailRow(title: "SIM (ICCID)", value: maskedICCID)
                if let latest {
                    DetailRow(title: "Saved navigation points", value: fmt(latest.naviPointsSaved))
                    DetailRow(title: "Phone contacts in car", value: fmt(latest.phoneContacts))
                }
                DetailRow(title: "Last connection", value: car?.lastConnection?.formatted(date: .abbreviated, time: .shortened) ?? "–", last: true)
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ModernTheme.surface))
        }
    }

    private var maskedICCID: String {
        guard let iccid = car?.iccid, iccid.count > 4 else { return car?.iccid ?? "–" }
        return "•••• " + iccid.suffix(4)
    }

    // MARK: Loading

    private func load() async {
        guard let vin = car?.vin else { return }
        loading = true
        let since = Calendar.current.date(byAdding: .day, value: -120, to: Date())
        do {
            trips = try await ProbeLoader.trips(session, vin: vin, since: since, maxPages: 4).trips
        } catch {
            print("Trips unavailable: \(error)")
        }
        do {
            latest = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).probe.latest.get).value
            }
        } catch {
            print("Latest probe data unavailable: \(error)")
        }
        do {
            troubleHistory = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).probe.dtc.get(page: nil, pageSize: 20)).value.results
            }
        } catch {
            print("Trouble history unavailable: \(error)")
        }
        do {
            let abs = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).probe.abs.get(page: nil, pageSize: 20)).value
            }
            absEvents = abs.results.sorted { $0.timestamp > $1.timestamp }
            absCount = abs.count
        } catch {
            print("ABS history unavailable: \(error)")
        }
        loading = false
    }
}

// MARK: - Pieces

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

func describe(_ v: AnyJSON) -> String {
    switch v {
    case .string(let s): return s
    case .bool(let b): return b ? "true" : "false"
    case .number(let d):
        if d == d.rounded() && abs(d) < 1e15 { return String(Int(d)) }
        return String(format: "%.3f", d)
    case .array(let a): return "[" + a.map(describe).joined(separator: ", ") + "]"
    case .object(let o):
        return o.keys.sorted().map { "\($0): \(describe(o[$0]!))" }.joined(separator: "\n")
    }
}

private struct StatusRow: View {
    enum Level { case good, warning, serious, unknown }
    let level: Level
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    private var icon: String {
        switch level {
        case .good: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.circle.fill"
        case .serious: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    private var color: Color {
        switch level {
        case .good: return ModernTheme.statusGood
        case .warning: return ModernTheme.statusWarning
        case .serious: return ModernTheme.statusSerious
        case .unknown: return ModernTheme.tertiary
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(color)
                .frame(width: 24)
            Text(title).font(.system(size: 15, weight: .medium))
            Spacer()
            Text(detail).font(.subheadline).foregroundStyle(ModernTheme.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

private struct DetailRow: View {
    let title: LocalizedStringKey
    let value: String
    var selectable = false
    var last = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline).foregroundStyle(ModernTheme.secondary)
                Spacer(minLength: 12)
                if selectable {
                    Text(value).font(.subheadline.monospacedDigit()).textSelection(.enabled)
                } else {
                    Text(value).font(.subheadline.monospacedDigit())
                }
            }
            .multilineTextAlignment(.trailing)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            if !last { Divider().overlay(ModernTheme.hairline).padding(.leading, 14) }
        }
    }
}

private struct CapacityBars: View {
    let bars: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 3) {
                ForEach(0..<12, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(i < bars ? ModernTheme.series[2] : ModernTheme.surfaceRaised)
                        .frame(height: 14)
                }
            }
            Text("Capacity bars \(bars)/12")
                .font(.caption)
                .foregroundStyle(ModernTheme.secondary)
        }
    }
}
