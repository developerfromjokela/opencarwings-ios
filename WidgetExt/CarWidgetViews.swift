//
//  CarWidgetViews.swift
//  WidgetExt
//
//  Home screen (small, medium) and lock screen (circular, inline) layouts
//  for the car widget, plus climate / refresh buttons that run right from
//  the widget.
//

import WidgetKit
import SwiftUI
import AppIntents
import RestAPI
import Get
import KeychainAccess

private let chargeGreen = Color(red: 0.20, green: 0.84, blue: 0.42)
private let climateBlue = Color(red: 0.24, green: 0.52, blue: 1.0)

extension CarChargeEntry {
    /// Extra details for the bigger widgets.
    mutating func fill(from car: Car) {
        vin = car.vin
        isCharging = car.evInfo.isCharging == true || car.evInfo.isQuickCharging == true
        isQuick = car.evInfo.isQuickCharging == true
        pluggedIn = car.evInfo.isPluggedIn == true
        climateOn = car.evInfo.isAcStatus == true
        rangeKm = car.evInfo.rangeAcoff
        updated = car.evInfo.lastUpdated
        let invalid: Set<Int> = [2047, 4097]
        var minutes: Int? = nil
        if let v = car.evInfo.limitChgTime, !invalid.contains(v) { minutes = v }
        if let v = car.evInfo.fullChgTime, !invalid.contains(v) { minutes = v }
        if car.evInfo.isObc6kwAvail == true, let v = car.evInfo.obc6kw, !invalid.contains(v) { minutes = v }
        minutesLeft = minutes
    }

    var rangeText: String? {
        guard let km = rangeKm, km > 0 else { return nil }
        if Locale.current.measurementSystem == .us || Locale.current.measurementSystem == .uk {
            return "\(Int(Double(km) / 1.609344)) mi"
        }
        return "\(km) km"
    }

    var statusText: String {
        if isCharging {
            if isQuick { return NSLocalizedString("Quick charging", comment: "") }
            if let m = minutesLeft, m > 0 {
                let h = m / 60, r = m % 60
                let left = h == 0 ? "\(r) min" : (r == 0 ? "\(h) h" : "\(h) h \(r) min")
                return String(format: NSLocalizedString("Charging · %@ left", comment: ""), left)
            }
            return NSLocalizedString("Charging", comment: "")
        }
        if pluggedIn { return NSLocalizedString("Plugged in", comment: "") }
        return NSLocalizedString("Parked", comment: "")
    }
}

/// Picks the layout for the widget family.
struct CarWidgetRouter: View {
    var entry: CarChargeEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .systemSmall: SmallCarWidget(entry: entry)
        case .systemMedium: MediumCarWidget(entry: entry)
        case .accessoryCircular: CircularCarWidget(entry: entry)
        case .accessoryInline: InlineCarWidget(entry: entry)
        default: CarChargeWidgetEntryView(entry: entry)
        }
    }
}

private struct BatteryRing: View {
    var soc: Double
    var charging: Bool
    var lineWidth: CGFloat = 7

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(soc, 0), 100) / 100)
                .stroke(charging ? chargeGreen : (soc < 20 ? Color.orange : Color.white),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

private struct SmallCarWidget: View {
    var entry: CarChargeEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                Image(entry.carType)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 38)
                Spacer()
                if entry.isCharging {
                    Image(systemName: "bolt.fill").foregroundStyle(chargeGreen)
                } else if entry.climateOn {
                    Image(systemName: "fan.fill").foregroundStyle(climateBlue)
                }
            }
            Spacer(minLength: 0)
            Text("\(Int(entry.chargePercentage))%")
                .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.7)
            if let range = entry.rangeText {
                Text(range).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(entry.statusText)
                .font(.caption2)
                .foregroundStyle(entry.isCharging ? chargeGreen : .secondary)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
    }
}

private struct MediumCarWidget: View {
    var entry: CarChargeEntry

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                BatteryRing(soc: entry.chargePercentage, charging: entry.isCharging, lineWidth: 8)
                VStack(spacing: 0) {
                    Text("\(Int(entry.chargePercentage))%")
                        .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                    if let range = entry.rangeText {
                        Text(range).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 96, height: 96)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(entry.carType)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 26)
                    Text(entry.carName)
                        .font(.headline)
                        .lineLimit(1)
                }
                HStack(spacing: 4) {
                    if entry.isCharging { Image(systemName: "bolt.fill").foregroundStyle(chargeGreen) }
                    Text(entry.statusText)
                        .foregroundStyle(entry.isCharging ? chargeGreen : .secondary)
                        .lineLimit(1)
                }
                .font(.caption)
                if let updated = entry.updated {
                    Text(updated, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                if !entry.vin.isEmpty {
                    HStack(spacing: 8) {
                        Button(intent: WidgetCommandIntent(vin: entry.vin, command: entry.climateOn ? 4 : 3)) {
                            Label(entry.climateOn ? String(localized: "Climate off") : String(localized: "Climate"), systemImage: entry.climateOn ? "fan.slash" : "fan")
                                .font(.caption.weight(.semibold))
                        }
                        .tint(entry.climateOn ? climateBlue : .gray)
                        Button(intent: WidgetCommandIntent(vin: entry.vin, command: 1)) {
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
    }
}

private struct CircularCarWidget: View {
    var entry: CarChargeEntry

    var body: some View {
        Gauge(value: min(max(entry.chargePercentage, 0), 100), in: 0...100) {
            Image(systemName: entry.isCharging ? "bolt.fill" : "car.fill")
        } currentValueLabel: {
            Text("\(Int(entry.chargePercentage))")
        }
        .gaugeStyle(.accessoryCircular)
    }
}

private struct InlineCarWidget: View {
    var entry: CarChargeEntry

    var body: some View {
        let parts = ["\(Int(entry.chargePercentage))%", entry.rangeText].compactMap { $0 }.joined(separator: " · ")
        Label(parts, systemImage: entry.isCharging ? "bolt.fill" : "car.fill")
    }
}

// MARK: - Widget buttons

struct WidgetCommandIntent: AppIntent {
    static var title: LocalizedStringResource = "Car command"
    static var isDiscoverable = false

    @Parameter(title: "VIN") var vin: String
    @Parameter(title: "Command") var command: Int

    init() {}

    init(vin: String, command: Int) {
        self.vin = vin
        self.command = command
    }

    func perform() async throws -> some IntentResult {
        let keychain = KeychainConfig.keychain()
        var server = (try? keychain.get("ocw_server")) ?? ""
        if server.isEmpty { server = "https://opencarwings.viaaq.eu" }
        let token = (try? keychain.get("ocw_access_token")) ?? ""
        let refresh = (try? keychain.get("ocw_refresh_token")) ?? ""
        // Only the harmless commands: refresh, climate on/off.
        guard [1, 3, 4].contains(command), !token.isEmpty else { return .result() }

        let body = Paths.api.command.vin(vin).post(.init(commandType: Double(command), commandPayload: nil, commandPin: nil))
        let client = OCWAPIClientFactory.createAPIClient(server, token)
        do {
            _ = try await client.send(body)
        } catch let e as OCWAPIError {
            if case let .ok(newToken) = await SessionHandler.checkAndRenewSession(client, e, refresh, token), let newToken {
                try? keychain.set(newToken.access ?? "", key: "ocw_access_token")
                try? keychain.set(newToken.refresh ?? "", key: "ocw_refresh_token")
                _ = try? await OCWAPIClientFactory.createAPIClient(server, newToken.access ?? "").send(body)
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
