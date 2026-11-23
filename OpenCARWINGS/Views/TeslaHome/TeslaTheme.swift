//
//  TeslaTheme.swift
//  OpenCARWINGS
//
//  Shared look for the Tesla-style screens: colours, tiles, haptics, helpers.
//

import SwiftUI
import UIKit
import RestAPI

typealias SendCommand = (Int, Bool, [String: AnyJSON]?) async -> Void

enum TeslaTheme {
    static let background = Color.black
    static let surface = Color(white: 0.11)
    static let surfaceRaised = Color(white: 0.16)
    static let hairline = Color.white.opacity(0.08)
    static let secondary = Color.white.opacity(0.55)
    static let tertiary = Color.white.opacity(0.32)
    static let active = Color(red: 0.24, green: 0.52, blue: 1.0)   // "on" blue
    static let charging = Color(red: 0.20, green: 0.84, blue: 0.42)
    static let warning = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let climateHot = Color(red: 1.0, green: 0.45, blue: 0.20)

    /// Categorical chart colours, stepped for a dark surface. Always assign in this
    /// order and keep a colour on the same entity across charts.
    static let series: [Color] = [
        Color(hex: 0x3987E5), // blue
        Color(hex: 0xD95926), // orange
        Color(hex: 0x199E70), // aqua
        Color(hex: 0xC98500), // yellow
        Color(hex: 0xD55181), // magenta
        Color(hex: 0x0CA30C), // green
        Color(hex: 0x9085E9), // violet
        Color(hex: 0xE66767), // red
    ]
    static let statusGood = Color(hex: 0x0CA30C)
    static let statusWarning = Color(hex: 0xFAB219)
    static let statusSerious = Color(hex: 0xEC835A)
    static let statusCritical = Color(hex: 0xD03B3B)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: - Haptics

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func thunk() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

// MARK: - Surfaces

struct TeslaCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(TeslaTheme.surface)
            )
    }
}

struct TeslaSectionTitle: View {
    var text: LocalizedStringKey
    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(TeslaTheme.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

/// Big number + small unit + caption, used on stat cards.
struct TeslaMetric: View {
    var value: String
    var caption: LocalizedStringKey
    var icon: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(TeslaTheme.secondary)
            }
            Text(value)
                .font(.system(size: 22, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(caption)
                .font(.caption)
                .foregroundStyle(TeslaTheme.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Square control tile (Controls screen).
struct TeslaControlTile: View {
    var icon: String
    var title: LocalizedStringKey
    var subtitle: LocalizedStringKey? = nil
    var isOn: Bool = false
    var isLoading: Bool = false
    var tint: Color = TeslaTheme.active
    var action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    if isLoading {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(isOn ? tint : .white)
                            .symbolEffect(.bounce, value: isOn)
                    }
                }
                .frame(width: 30, height: 30, alignment: .leading)
                Spacer(minLength: 18)
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(isOn ? tint : TeslaTheme.secondary)
                        .lineLimit(1)
                        .padding(.top, 2)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isOn ? tint.opacity(0.16) : TeslaTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(isOn ? tint.opacity(0.45) : .clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(TeslaPressStyle())
        .disabled(isLoading)
    }
}

struct TeslaPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Car state helpers

extension Car {
    var socValue: Double { evInfo.socDisplay ?? evInfo.soc ?? 0 }
    var isChargingNow: Bool { evInfo.isCharging == true || evInfo.isQuickCharging == true }
    var isClimateOn: Bool { evInfo.isAcStatus == true }

    func supports(_ command: Int) -> Bool { supportedCommands?.contains(command) == true }

    func isBusy(_ commands: Int...) -> Bool {
        isCommandRequested == true && commands.contains(commandType ?? -1)
    }

    /// Minutes until charged, choosing the best estimate the TCU reports.
    var chargeMinutesLeft: Int? {
        let invalid: Set<Int> = [2047, 4097]
        var estimate: Int? = nil
        if let v = evInfo.limitChgTime, !invalid.contains(v) { estimate = v }
        if let v = evInfo.fullChgTime, !invalid.contains(v) { estimate = v }
        if evInfo.isObc6kwAvail == true, let v = evInfo.obc6kw, !invalid.contains(v) { estimate = v }
        return estimate
    }

    /// Usable pack capacity in kWh (80 Wh per GID, scaled by state of health).
    var packKWh: Double {
        let newWh = Double((evInfo.maxGids ?? 0) * 80)
        return newWh * Double(evInfo.soh ?? 0) / 100.0 / 1000.0
    }

    var modelName: String {
        if vin.starts(with: "VSK") {
            return tcuVer == "TCU033" ? "e-NV200 40 kWh" : "e-NV200"
        }
        switch tcuVer ?? tcuVersion ?? "" {
        case "TCU033": return "LEAF ZE1"
        case "TCU032": return "LEAF AZE0"
        case "06.42": return "LEAF AZE0"
        default: return "LEAF"
        }
    }
}

func relativeTime(_ date: Date?) -> String? {
    guard let date else { return nil }
    if abs(date.timeIntervalSinceNow) < 60 {
        return NSLocalizedString("just now", comment: "Updated less than a minute ago")
    }
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .short
    return f.localizedString(for: date, relativeTo: Date())
}

func formatMinutes(_ minutes: Int) -> String {
    let h = minutes / 60, m = minutes % 60
    if h == 0 { return "\(m) min" }
    return m == 0 ? "\(h) h" : "\(h) h \(m) min"
}

/// Long durations (lifetime totals) as whole hours, e.g. "1,284 h".
func formatHours(_ seconds: Int?) -> String {
    guard let seconds else { return "–" }
    if seconds < 3600 { return "\(seconds / 60) min" }
    return (seconds / 3600).formatted() + " h"
}
