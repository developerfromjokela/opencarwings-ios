//
//  ModernClimateView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import SwiftUI
import RestAPI

struct ModernClimateView: View {
    @Binding var car: RestAPI.Car?
    let sendCommand: SendCommand

    @AppStorage("climate_temp_c") private var targetC: Double = 21

    private var isOn: Bool { car?.isClimateOn == true }
    private var busy: Bool { car?.isBusy(3, 4) == true }
    private var supportsSetPoint: Bool { car?.tcuType == .ficosa2016 }

    // The car's own climate panel runs from 16 to 30 °C, and the TCU takes the same range.
    private static let range = 16.0...30.0
    private var setPoint: Double { min(max(targetC, Self.range.lowerBound), Self.range.upperBound) }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                status
                    .padding(.top, 12)

                if supportsSetPoint {
                    temperatureStepper
                }

                powerButton

                rangeImpact
                    .padding(.horizontal, 16)

                Text("Climate runs from the main battery. On older TCUs it stops by itself after about 15 minutes or when the car is unlocked.")
                    .font(.footnote)
                    .foregroundStyle(ModernTheme.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .padding(.bottom, 32)
            }
        }
        .background(ModernTheme.background.ignoresSafeArea())
        .navigationTitle(Text("Climate"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await sendCommand(1, true, nil) }
    }

    private var status: some View {
        VStack(spacing: 6) {
            if car?.tcuVer == "TCU033", let cabin = car?.evInfo.cabinTemp {
                Text(formatTemp(Measurement(value: cabin, unit: .celsius), true))
                    .font(.system(size: 20, weight: .medium, design: .rounded))
                Text("Interior")
                    .font(.caption)
                    .foregroundStyle(ModernTheme.secondary)
            }
            Text(isOn ? "Climate on" : "Climate off")
                .font(.subheadline)
                .foregroundStyle(isOn ? ModernTheme.active : ModernTheme.secondary)
            if isOn, let started = relativeTime(car?.evInfo.acLastStarted) {
                Text("Started \(started)")
                    .font(.caption)
                    .foregroundStyle(ModernTheme.tertiary)
            }
        }
    }

    private var temperatureStepper: some View {
        HStack(spacing: 36) {
            stepButton("chevron.left") { targetC = max(Self.range.lowerBound, setPoint - 1) }
                .disabled(setPoint <= Self.range.lowerBound)
            Text(formatTemp(Measurement(value: setPoint, unit: .celsius)))
                .font(.system(size: 56, weight: .thin, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: setPoint))
                .frame(minWidth: 150)
            stepButton("chevron.right") { targetC = min(Self.range.upperBound, setPoint + 1) }
                .disabled(setPoint >= Self.range.upperBound)
        }
        .animation(.snappy, value: targetC)
        .disabled(isOn)
        .opacity(isOn ? 0.5 : 1)
    }

    private func stepButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .light))
                .frame(width: 48, height: 48)
                .background(Circle().fill(ModernTheme.surface))
        }
        .buttonStyle(ModernPressStyle())
        .foregroundStyle(.white)
    }

    private var powerButton: some View {
        Button {
            Haptics.thunk()
            Task {
                car?.isCommandRequested = true
                car?.commandType = isOn ? 4 : 3
                if isOn {
                    await sendCommand(4, true, nil)
                } else if supportsSetPoint {
                    let local = correctTemps(Measurement(value: setPoint, unit: .celsius))
                    await sendCommand(3, true, [
                        "unit": AnyJSON.number(local.unit == UnitTemperature.fahrenheit ? 1 : 0),
                        "temp": AnyJSON.number(local.value.rounded())
                    ])
                } else {
                    await sendCommand(3, true, nil)
                }
            }
        } label: {
            ZStack {
                Circle()
                    .fill(isOn ? ModernTheme.active.opacity(0.18) : ModernTheme.surface)
                Circle()
                    .stroke(isOn ? ModernTheme.active : Color.white.opacity(0.12), lineWidth: 2)
                if busy {
                    ProgressView().tint(.white).scaleEffect(1.4)
                } else {
                    Image(systemName: "power")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(isOn ? ModernTheme.active : .white)
                }
            }
            .frame(width: 128, height: 128)
            .shadow(color: isOn ? ModernTheme.active.opacity(0.45) : .clear, radius: 24)
        }
        .buttonStyle(ModernPressStyle())
        .disabled(busy || car?.isCommandRequested == true)
        .animation(.easeInOut(duration: 0.35), value: isOn)
    }

    private var rangeImpact: some View {
        let off = car?.evInfo.rangeAcoff ?? 0
        let on = car?.evInfo.rangeAcon ?? 0
        return ModernCard {
            HStack {
                ModernMetric(value: formatDistance(Measurement(value: Double(off), unit: UnitLength.kilometers)),
                            caption: "Range, climate off", icon: "fanblades.slash")
                ModernMetric(value: formatDistance(Measurement(value: Double(on), unit: UnitLength.kilometers)),
                            caption: "Range, climate on", icon: "fanblades")
                if off > on {
                    ModernMetric(value: "−" + formatDistance(Measurement(value: Double(off - on), unit: UnitLength.kilometers)),
                                caption: "Climate cost", icon: "arrow.down.right")
                }
            }
        }
    }
}
