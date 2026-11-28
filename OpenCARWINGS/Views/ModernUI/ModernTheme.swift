//
//  ModernTheme.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import SwiftUI
import UIKit
import RestAPI

typealias SendCommand = (Int, Bool, [String: AnyJSON]?) async -> Void

enum ModernTheme {
    static let background = Color.black
    static let surface = Color(white: 0.11)
    static let surfaceRaised = Color(white: 0.16)
    static let hairline = Color.white.opacity(0.08)
    static let secondary = Color.white.opacity(0.55)
    static let tertiary = Color.white.opacity(0.32)
    static let active = Color(red: 0.24, green: 0.52, blue: 1.0)
    static let charging = Color(red: 0.20, green: 0.84, blue: 0.42)
    static let warning = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let climateHot = Color(red: 1.0, green: 0.45, blue: 0.20)

    static let series: [Color] = [
        Color(hex: 0x3987E5),
        Color(hex: 0xD95926),
        Color(hex: 0x199E70),
        Color(hex: 0xC98500),
        Color(hex: 0xD55181),
        Color(hex: 0x0CA30C),
        Color(hex: 0x9085E9),
        Color(hex: 0xE66767),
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
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

// MARK: - Battery

enum BatteryLevel {
    static let low = 20.0

    // Charging wins over low, so a car on the plug never shows red
    static func color(soc: Double, charging: Bool) -> Color {
        if charging { return ModernTheme.charging }
        if soc < low { return ModernTheme.warning }
        return .white
    }

    // Home screen: red below 20 %, orange up to 40 %, green above
    static func homeColor(soc: Double, charging: Bool) -> Color {
        if charging { return ModernTheme.charging }
        if soc < low { return ModernTheme.warning }
        if soc <= 40 { return Color(hex: 0xFF9F0A) }
        return ModernTheme.charging
    }
}

// Light sweeping through a battery fill while the car charges
struct ChargeSweep: View {
    var duration: Double = 1.6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: duration) / duration
                GeometryReader { geo in
                    LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.4)
                        .offset(x: (t * 1.4 - 0.4) * geo.size.width)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Surfaces

struct ModernCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(ModernTheme.surface)
            )
    }
}

struct ModernSectionTitle: View {
    var text: LocalizedStringKey
    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(ModernTheme.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

struct ModernMetric: View {
    var value: String
    var caption: LocalizedStringKey
    var icon: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(ModernTheme.secondary)
            }
            Text(value)
                .font(.system(size: 22, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(caption)
                .font(.caption)
                .foregroundStyle(ModernTheme.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ModernControlTile: View {
    var icon: String
    var title: LocalizedStringKey
    var subtitle: LocalizedStringKey? = nil
    var isOn: Bool = false
    var isLoading: Bool = false
    var tint: Color = ModernTheme.active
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
                        .foregroundStyle(isOn ? tint : ModernTheme.secondary)
                        .lineLimit(1)
                        .padding(.top, 2)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isOn ? tint.opacity(0.16) : ModernTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(isOn ? tint.opacity(0.45) : .clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(ModernPressStyle())
        .disabled(isLoading)
    }
}

struct ModernPressStyle: ButtonStyle {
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

    var chargeMinutesLeft: Int? {
        let invalid: Set<Int> = [2047, 4097]
        var estimate: Int? = nil
        if let v = evInfo.limitChgTime, !invalid.contains(v) { estimate = v }
        if let v = evInfo.fullChgTime, !invalid.contains(v) { estimate = v }
        if evInfo.isObc6kwAvail == true, let v = evInfo.obc6kw, !invalid.contains(v) { estimate = v }
        return estimate
    }

    // 80 Wh per GID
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

func formatHours(_ seconds: Int?) -> String {
    guard let seconds else { return "–" }
    if seconds < 3600 { return "\(seconds / 60) min" }
    return (seconds / 3600).formatted() + " h"
}
