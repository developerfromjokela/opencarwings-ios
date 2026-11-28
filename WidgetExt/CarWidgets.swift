//
//  CarWidgets.swift
//  WidgetExt
//
//  Created by Tenaya Masai on 28.11.2026.
//

import WidgetKit
import SwiftUI
import AppIntents
import RestAPI

// MARK: - Configuration

struct CarOnlyIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Select Car"
    static var description = IntentDescription("Choose which car to show in the widget")

    @Parameter(title: "Car")
    var car: CarEntity?
}

enum TripPeriodEnum: String, AppEnum {
    case lastTrip
    case week

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Period"
    static var caseDisplayRepresentations: [TripPeriodEnum: DisplayRepresentation] = [
        .lastTrip: DisplayRepresentation(title: "Last trip"),
        .week: DisplayRepresentation(title: "This week"),
    ]
}

struct TripWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Select Car"
    static var description = IntentDescription("Choose which car to show in the widget")

    @Parameter(title: "Car")
    var car: CarEntity?

    @Parameter(title: "Show", default: TripPeriodEnum.lastTrip)
    var period: TripPeriodEnum
}

// MARK: - Car status timeline

struct CarStatusEntry: TimelineEntry {
    var date: Date
    var car: CarSnapshot?
    var lastTrip: TripStats? = nil
}

struct CarStatusProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CarStatusEntry {
        CarStatusEntry(date: Date(), car: .sample, lastTrip: TripStats(count: 1, km: 12.4, kwh: 1.9, start: Date()))
    }

    func snapshot(for configuration: CarOnlyIntent, in context: Context) async -> CarStatusEntry {
        if context.isPreview { return placeholder(in: context) }
        return await load(configuration, family: context.family)
    }

    func timeline(for configuration: CarOnlyIntent, in context: Context) async -> Timeline<CarStatusEntry> {
        let entry = await load(configuration, family: context.family)
        let minutes = entry.car == nil ? 5 : (entry.car?.charging == true ? 15 : 30)
        return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(Double(minutes) * 60)))
    }

    private func load(_ configuration: CarOnlyIntent, family: WidgetFamily) async -> CarStatusEntry {
        guard let selected = await WidgetAPI.selectedCar(configuration.car),
              let car = try? await WidgetAPI.car(vin: selected.id) else {
            return CarStatusEntry(date: Date(), car: nil)
        }
        var entry = CarStatusEntry(date: Date(), car: CarSnapshot(car))
        if family == .systemLarge, let trip = try? await WidgetAPI.trips(vin: selected.id, count: 1).first {
            entry.lastTrip = TripStats([trip])
        }
        return entry
    }
}

// MARK: - Trip timeline

struct TripEntry: TimelineEntry {
    var date: Date
    var period: TripPeriodEnum
    var stats: TripStats?
}

struct TripProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TripEntry {
        TripEntry(date: Date(), period: .lastTrip, stats: TripStats(count: 1, km: 12.4, kwh: 1.9, start: Date()))
    }

    func snapshot(for configuration: TripWidgetIntent, in context: Context) async -> TripEntry {
        if context.isPreview { return TripEntry(date: Date(), period: configuration.period, stats: placeholder(in: context).stats) }
        return await load(configuration)
    }

    func timeline(for configuration: TripWidgetIntent, in context: Context) async -> Timeline<TripEntry> {
        let entry = await load(configuration)
        return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(60 * 60)))
    }

    private func load(_ configuration: TripWidgetIntent) async -> TripEntry {
        guard let selected = await WidgetAPI.selectedCar(configuration.car),
              let trips = try? await WidgetAPI.trips(vin: selected.id, count: configuration.period == .week ? 100 : 1) else {
            return TripEntry(date: Date(), period: configuration.period, stats: nil)
        }
        switch configuration.period {
        case .lastTrip:
            return TripEntry(date: Date(), period: .lastTrip, stats: trips.first.map { TripStats([$0]) })
        case .week:
            let weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
            return TripEntry(date: Date(), period: .week, stats: TripStats(trips.filter { $0.startTs >= weekStart }))
        }
    }
}

// MARK: - Shared pieces

private struct WidgetBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.containerBackground(for: .widget) {
            LinearGradient(colors: [SwiftUI.Color(white: 0.13), SwiftUI.Color.black], startPoint: .top, endPoint: .bottom)
        }
    }
}

private extension View {
    func carWidgetBackground() -> some View { modifier(WidgetBackground()) }
}

private struct WidgetTitle: View {
    var icon: String
    var title: LocalizedStringKey
    var tint: SwiftUI.Color = .secondary

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .font(.caption.weight(.semibold))
        .lineLimit(1)
    }
}

private struct NoCarView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "car.fill").font(.title2).foregroundStyle(.secondary)
            Text("No car data yet")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct Ring: View {
    var soc: Double
    var charging: Bool
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(SwiftUI.Color.white.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(soc, 0), 100) / 100)
                .stroke(charging ? WidgetColors.charge : (soc < 20 ? SwiftUI.Color.orange : SwiftUI.Color.white),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

private struct BatteryBar: View {
    var soc: Double
    var charging: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(SwiftUI.Color.white.opacity(0.15))
                Capsule()
                    .fill(charging ? WidgetColors.charge : (soc < 20 ? SwiftUI.Color.orange : SwiftUI.Color.white))
                    .frame(width: geo.size.width * min(max(soc, 0), 100) / 100)
            }
        }
        .frame(height: 6)
    }
}

private func shortTemp(_ celsius: Double) -> String {
    "\(Int(correctTemps(Measurement(value: celsius, unit: .celsius)).value.rounded()))°"
}

// MARK: - Range

private struct RangeWidgetView: View {
    var entry: CarStatusEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let car = entry.car {
            if family == .accessoryRectangular {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: car.charging ? "bolt.fill" : "road.lanes")
                        Text(WidgetFormat.range(car.rangeKm)).font(.headline)
                    }
                    Gauge(value: min(max(car.soc, 0), 100), in: 0...100) { EmptyView() }
                        .gaugeStyle(.accessoryLinearCapacity)
                    Text("\(Int(car.soc))% battery").font(.caption2)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetTitle(icon: car.charging ? "bolt.fill" : "road.lanes", title: "Range",
                                tint: car.charging ? WidgetColors.charge : .secondary)
                    Spacer(minLength: 0)
                    Text(WidgetFormat.range(car.rangeKm))
                        .font(.system(size: 32, weight: .semibold, design: .rounded).monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text("With climate on: \(WidgetFormat.range(car.rangeAcOnKm))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        BatteryBar(soc: car.soc, charging: car.charging)
                        Text("\(Int(car.soc))%").font(.caption2.weight(.semibold).monospacedDigit())
                    }
                }
                .foregroundStyle(.white)
            }
        } else {
            NoCarView()
        }
    }
}

struct CarRangeWidget: Widget {
    let kind = "CarRangeWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: CarOnlyIntent.self, provider: CarStatusProvider()) { entry in
            RangeWidgetView(entry: entry).carWidgetBackground()
        }
        .configurationDisplayName("Range")
        .description("Range with climate off and on, and the battery level.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

// MARK: - Climate

private struct ClimateWidgetView: View {
    var entry: CarStatusEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let car = entry.car {
            if family == .accessoryCircular {
                if let cabin = car.cabinTemp {
                    Gauge(value: min(max(cabin, -20), 40), in: -20...40) {
                        Image(systemName: "thermometer.medium")
                    } currentValueLabel: {
                        Text(shortTemp(cabin))
                    }
                    .gaugeStyle(.accessoryCircular)
                    .tint(Gradient(colors: [WidgetColors.climate, WidgetColors.charge, WidgetColors.hot]))
                    .widgetAccentable()
                } else {
                    ZStack {
                        AccessoryWidgetBackground()
                        VStack(spacing: 1) {
                            Image(systemName: car.climateOn ? "fan.fill" : "fan")
                            Text(LocalizedStringKey(car.climateOn ? "On" : "Off")).font(.caption2)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetTitle(icon: car.climateOn ? "fan.fill" : "fan", title: "Climate",
                                tint: car.climateOn ? WidgetColors.climate : .secondary)
                    Spacer(minLength: 0)
                    if let cabin = car.cabinTemp {
                        Text(WidgetFormat.temp(cabin))
                            .font(.system(size: 32, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(WidgetColors.cabin(cabin))
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text(LocalizedStringKey(car.climateOn ? "Cabin · climate on" : "Cabin · climate off"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(LocalizedStringKey(car.climateOn ? "On" : "Off"))
                            .font(.system(size: 32, weight: .semibold, design: .rounded))
                            .foregroundStyle(car.climateOn ? WidgetColors.climate : .white)
                    }
                    Spacer(minLength: 0)
                    if !car.vin.isEmpty {
                        Button(intent: WidgetCommandIntent(vin: car.vin, command: car.climateOn ? 4 : 3)) {
                            Label(LocalizedStringKey(car.climateOn ? "Stop" : "Start"), systemImage: "power")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(car.climateOn ? WidgetColors.climate : .gray)
                    }
                }
                .foregroundStyle(.white)
            }
        } else {
            NoCarView()
        }
    }
}

struct CarClimateWidget: Widget {
    let kind = "CarClimateWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: CarOnlyIntent.self, provider: CarStatusProvider()) { entry in
            ClimateWidgetView(entry: entry).carWidgetBackground()
        }
        .configurationDisplayName("Climate")
        .description("Cabin temperature and a button to start or stop the climate.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

// MARK: - Charging

private struct ChargingWidgetView: View {
    var entry: CarStatusEntry
    @Environment(\.widgetFamily) private var family

    private func icon(_ car: CarSnapshot) -> String {
        car.charging ? "bolt.fill" : (car.pluggedIn ? "powerplug.fill" : "powerplug")
    }

    @ViewBuilder
    private func detail(_ car: CarSnapshot) -> some View {
        if let finish = car.finishDate {
            Text("Ready at \(finish, style: .time)")
        } else if car.charging, let m = car.minutesLeft, m > 0 {
            Text("\(WidgetFormat.duration(m)) left")
        } else {
            Text(WidgetFormat.range(car.rangeKm))
        }
    }

    var body: some View {
        if let car = entry.car {
            if family == .systemMedium {
                HStack(spacing: 14) {
                    ZStack {
                        Ring(soc: car.soc, charging: car.charging)
                        Text("\(Int(car.soc))%")
                            .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                    }
                    .frame(width: 96, height: 96)
                    VStack(alignment: .leading, spacing: 5) {
                        WidgetTitle(icon: icon(car), title: "Charging", tint: car.charging ? WidgetColors.charge : .secondary)
                        Text(car.statusText)
                            .font(.headline)
                            .foregroundStyle(car.charging ? WidgetColors.charge : .white)
                        detail(car).font(.caption).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        if !car.vin.isEmpty {
                            HStack(spacing: 8) {
                                if car.pluggedIn && !car.charging {
                                    Button(intent: WidgetCommandIntent(vin: car.vin, command: 2)) {
                                        Label("Start charging", systemImage: "bolt")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .tint(WidgetColors.charge)
                                }
                                Button(intent: WidgetCommandIntent(vin: car.vin, command: 1)) {
                                    Image(systemName: "arrow.clockwise").font(.caption.weight(.semibold))
                                }
                                .tint(.gray)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetTitle(icon: icon(car), title: "Charging", tint: car.charging ? WidgetColors.charge : .secondary)
                    Spacer(minLength: 0)
                    Text("\(Int(car.soc))%")
                        .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                        .minimumScaleFactor(0.7)
                    Text(car.statusText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(car.charging ? WidgetColors.charge : .secondary)
                        .lineLimit(1)
                    detail(car)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
            }
        } else {
            NoCarView()
        }
    }
}

struct CarChargingWidget: Widget {
    let kind = "CarChargingStatusWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: CarOnlyIntent.self, provider: CarStatusProvider()) { entry in
            ChargingWidgetView(entry: entry).carWidgetBackground()
        }
        .configurationDisplayName("Charging")
        .description("Plugged in or not, charging, and when it will be done. The medium size can start charging.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Dashboard

private struct DashTile<Value: View>: View {
    var icon: String
    var title: LocalizedStringKey
    var tint: SwiftUI.Color = .secondary
    @ViewBuilder var value: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon).foregroundStyle(tint)
                Text(title).foregroundStyle(.secondary)
            }
            .font(.caption2.weight(.semibold))
            value
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(SwiftUI.Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct DashboardWidgetView: View {
    var entry: CarStatusEntry

    var body: some View {
        if let car = entry.car {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(car.image)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 26)
                    Text(car.name).font(.headline).lineLimit(1)
                    Spacer(minLength: 0)
                    if let updated = car.updated {
                        Text(updated, style: .relative)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.trailing)
                    }
                }

                HStack(spacing: 16) {
                    ZStack {
                        Ring(soc: car.soc, charging: car.charging, lineWidth: 9)
                        VStack(spacing: 0) {
                            Text("\(Int(car.soc))%")
                                .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                            Text(WidgetFormat.range(car.rangeKm)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 104, height: 104)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            if car.charging { Image(systemName: "bolt.fill") }
                            Text(car.statusText)
                        }
                        .font(.headline)
                        .foregroundStyle(car.charging ? WidgetColors.charge : .white)
                        if let finish = car.finishDate {
                            Text("Ready at \(finish, style: .time)").font(.caption).foregroundStyle(.secondary)
                        }
                        Text(LocalizedStringKey(car.climateOn ? "Climate on" : "Climate off"))
                            .font(.caption)
                            .foregroundStyle(car.climateOn ? WidgetColors.climate : .secondary)
                    }
                    Spacer(minLength: 0)
                }

                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        DashTile(icon: "road.lanes", title: "Range, climate on") {
                            Text(WidgetFormat.range(car.rangeAcOnKm))
                        }
                        if let cabin = car.cabinTemp {
                            DashTile(icon: "thermometer.medium", title: "Cabin", tint: WidgetColors.cabin(cabin)) {
                                Text(WidgetFormat.temp(cabin)).foregroundStyle(WidgetColors.cabin(cabin))
                            }
                        } else {
                            DashTile(icon: car.climateOn ? "fan.fill" : "fan", title: "Climate",
                                     tint: car.climateOn ? WidgetColors.climate : .secondary) {
                                Text(LocalizedStringKey(car.climateOn ? "On" : "Off"))
                            }
                        }
                    }
                    GridRow {
                        DashTile(icon: car.pluggedIn ? "powerplug.fill" : "powerplug", title: "Charger") {
                            Text(LocalizedStringKey(car.pluggedIn ? "Plugged in" : "Not plugged in"))
                        }
                        DashTile(icon: "point.topleft.down.to.point.bottomright.curvepath", title: "Last trip") {
                            if let trip = entry.lastTrip {
                                Text("\(WidgetFormat.distance(trip.km, digits: 1)) · \(WidgetFormat.efficiency(trip.whPerKm))")
                            } else {
                                Text("–")
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                if !car.vin.isEmpty {
                    HStack(spacing: 8) {
                        Button(intent: WidgetCommandIntent(vin: car.vin, command: car.climateOn ? 4 : 3)) {
                            Label(LocalizedStringKey(car.climateOn ? "Climate off" : "Climate"), systemImage: car.climateOn ? "fan.slash" : "fan")
                                .frame(maxWidth: .infinity)
                        }
                        .tint(car.climateOn ? WidgetColors.climate : .gray)
                        if car.pluggedIn && !car.charging {
                            Button(intent: WidgetCommandIntent(vin: car.vin, command: 2)) {
                                Label("Charge", systemImage: "bolt")
                                    .frame(maxWidth: .infinity)
                            }
                            .tint(WidgetColors.charge)
                        }
                        Button(intent: WidgetCommandIntent(vin: car.vin, command: 1)) {
                            Image(systemName: "arrow.clockwise")
                        }
                        .tint(.gray)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                }
            }
            .foregroundStyle(.white)
        } else {
            NoCarView()
        }
    }
}

struct CarDashboardWidget: Widget {
    let kind = "CarDashboardWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: CarOnlyIntent.self, provider: CarStatusProvider()) { entry in
            DashboardWidgetView(entry: entry).carWidgetBackground()
        }
        .configurationDisplayName("Dashboard")
        .description("Battery, range, charging, climate, cabin temperature and the last trip, with buttons.")
        .supportedFamilies([.systemLarge])
    }
}

// MARK: - Trips

private struct TripWidgetView: View {
    var entry: TripEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetTitle(icon: "point.topleft.down.to.point.bottomright.curvepath",
                        title: entry.period == .week ? "This week" : "Last trip")
            Spacer(minLength: 0)
            if let stats = entry.stats, stats.count > 0 {
                Text(WidgetFormat.distance(stats.km, digits: stats.km < 100 ? 1 : 0))
                    .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(WidgetFormat.efficiency(stats.whPerKm))
                    .font(.caption.weight(.semibold))
                Spacer(minLength: 0)
                Group {
                    if entry.period == .week {
                        Text("\(stats.count) trips")
                    } else if let start = stats.start {
                        Text(start, format: .dateTime.weekday(.abbreviated).hour().minute())
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                if let kwh = stats.kwh {
                    Text("\(kwh.formatted(.number.precision(.fractionLength(1)))) kWh")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(LocalizedStringKey(entry.period == .week ? "No trips this week" : "No trips yet"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
    }
}

struct CarTripWidget: Widget {
    let kind = "CarTripWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: TripWidgetIntent.self, provider: TripProvider()) { entry in
            TripWidgetView(entry: entry).carWidgetBackground()
        }
        .configurationDisplayName("Trips")
        .description("The last trip, or this week's driving: distance and consumption.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Control Centre

@available(iOS 18.0, *)
struct SelectCarControlIntent: ControlConfigurationIntent {
    static var title: LocalizedStringResource = "Select Car"

    @Parameter(title: "Car")
    var car: CarEntity?
}

struct CarControlValue: Sendable {
    var vin: String
    var climateOn: Bool
}

@available(iOS 18.0, *)
struct CarControlProvider: AppIntentControlValueProvider {
    func previewValue(configuration: SelectCarControlIntent) -> CarControlValue {
        CarControlValue(vin: "", climateOn: false)
    }

    func currentValue(configuration: SelectCarControlIntent) async throws -> CarControlValue {
        guard let selected = await WidgetAPI.selectedCar(configuration.car) else {
            return CarControlValue(vin: "", climateOn: false)
        }
        let car = try await WidgetAPI.car(vin: selected.id)
        return CarControlValue(vin: car.vin, climateOn: car.evInfo.isAcStatus == true)
    }
}

@available(iOS 18.0, *)
struct SetClimateIntent: SetValueIntent {
    static var title: LocalizedStringResource = "Climate"
    static var isDiscoverable = false

    @Parameter(title: "VIN") var vin: String
    @Parameter(title: "On") var value: Bool

    init() {}

    init(vin: String) {
        self.vin = vin
    }

    func perform() async throws -> some IntentResult {
        if !vin.isEmpty { await WidgetAPI.send(vin: vin, command: value ? 3 : 4) }
        return .result()
    }
}

struct RefreshCarIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh car"
    static var isDiscoverable = false

    @Parameter(title: "VIN") var vin: String

    init() {}

    init(vin: String) {
        self.vin = vin
    }

    func perform() async throws -> some IntentResult {
        if !vin.isEmpty { await WidgetAPI.send(vin: vin, command: 1) }
        return .result()
    }
}

@available(iOS 18.0, *)
struct ClimateControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "CarClimateControl", provider: CarControlProvider()) { value in
            ControlWidgetToggle("Climate", isOn: value.climateOn, action: SetClimateIntent(vin: value.vin)) { isOn in
                Label(LocalizedStringKey(isOn ? "On" : "Off"), systemImage: isOn ? "fan.fill" : "fan")
            }
        }
        .displayName("Climate")
        .description("Start or stop the climate.")
    }
}

@available(iOS 18.0, *)
struct RefreshControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "CarRefreshControl", provider: CarControlProvider()) { value in
            ControlWidgetButton(action: RefreshCarIntent(vin: value.vin)) {
                Label("Refresh car", systemImage: "arrow.clockwise")
            }
        }
        .displayName("Refresh car")
        .description("Ask the car for fresh data.")
    }
}
