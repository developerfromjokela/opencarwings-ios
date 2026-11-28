//
//  ModernChargingView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import SwiftUI
import RestAPI
import Get

struct ModernChargingView: View {
    @Binding var token: String
    @Binding var refreshToken: String
    @Binding var serverUrl: String
    @Binding var car: RestAPI.Car?
    let sendCommand: SendCommand

    @State private var sessions: [CRMChargeHistory] = []
    @State private var loadedSessions = false

    private var soc: Double { car?.socValue ?? 0 }
    private var charging: Bool { car?.isChargingNow == true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                chargeBar
                actions
                batteryHealth
                recentSessions
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(ModernTheme.background.ignoresSafeArea())
        .navigationTitle(Text("Charging"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await sendCommand(1, true, nil)
            await loadSessions()
        }
        .task { await loadSessions() }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(formatPercentageValue(value: soc))
                .font(.system(size: 54, weight: .thin, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: soc))
                .foregroundStyle(soc < BatteryLevel.low && !charging ? ModernTheme.warning : .white)
            Text(statusLine)
                .font(.subheadline)
                .foregroundStyle(charging ? ModernTheme.charging : ModernTheme.secondary)
            Text(formatDistance(Measurement(value: Double(car?.evInfo.rangeAcoff ?? 0), unit: UnitLength.kilometers)) + " " + NSLocalizedString("estimated range", comment: "Caption after the range on the charging screen"))
                .font(.footnote)
                .foregroundStyle(ModernTheme.tertiary)
        }
        .padding(.top, 12)
        .padding(.horizontal, 8)
    }

    private var statusLine: String {
        guard let car else { return "" }
        if car.evInfo.isChargingInterrupted == true { return NSLocalizedString("Charging Interrupted", comment: "Charging state") }
        if car.evInfo.isQuickCharging == true { return NSLocalizedString("Quick-charging", comment: "Charging state") }
        if car.evInfo.isCharging == true {
            if let m = car.chargeMinutesLeft {
                return String(format: NSLocalizedString("Charging · %@ remaining", comment: "Charging state with the time left"), formatMinutes(m))
            }
            return NSLocalizedString("Charging", comment: "Charging state")
        }
        if car.evInfo.isChargeFinish == true { return NSLocalizedString("Charging complete", comment: "Charging state") }
        if car.evInfo.isPluggedIn == true {
            return car.evInfo.isPowerAvailable == true
                ? NSLocalizedString("Plugged in · ready to charge", comment: "Charging state")
                : NSLocalizedString("Plugged in · no power", comment: "Charging state")
        }
        return NSLocalizedString("Not plugged in", comment: "Charging state")
    }

    // MARK: Charge bar

    private var chargeBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(ModernTheme.surface)
                    Capsule()
                        .fill(LinearGradient(colors: [barColor.opacity(0.7), barColor],
                                             startPoint: .leading, endPoint: .trailing))
                        .overlay {
                            if charging { ChargeSweep().clipShape(Capsule()) }
                        }
                        .frame(width: max(14, w * min(soc, 100) / 100))
                        .shadow(color: charging || soc < BatteryLevel.low ? barColor.opacity(0.45) : .clear, radius: 10)
                    Rectangle()
                        .fill(Color.white.opacity(0.35))
                        .frame(width: 1.5, height: 26)
                        .offset(x: w * 0.8)
                }
            }
            .frame(height: 26)
            HStack {
                Text("0%")
                Spacer()
                Text("80%").padding(.trailing, 0)
                Text("100%").frame(width: 60, alignment: .trailing)
            }
            .font(.caption2)
            .foregroundStyle(ModernTheme.tertiary)
        }
        .animation(.easeInOut(duration: 0.5), value: soc)
        .animation(.easeInOut(duration: 0.4), value: charging)
    }

    private var barColor: Color { BatteryLevel.color(soc: soc, charging: charging) }

    // MARK: Actions

    private var actions: some View {
        HStack(spacing: 12) {
            ModernControlTile(icon: "bolt.fill", title: "Charge to 100%",
                             subtitle: charging ? LocalizedStringKey("Charging") : nil,
                             isOn: charging, isLoading: car?.isBusy(2) == true,
                             tint: ModernTheme.charging) {
                start(2)
            }
            .disabled(charging || car?.evInfo.isPluggedIn != true)
            if car?.supports(6) == true {
                ModernControlTile(icon: "bolt.badge.checkmark", title: "Charge to 80%",
                                 subtitle: "Kinder to the battery",
                                 isLoading: car?.isBusy(6) == true,
                                 tint: ModernTheme.charging) {
                    start(6)
                }
                .disabled(charging || car?.evInfo.isPluggedIn != true)
            }
        }
        .opacity(car?.evInfo.isPluggedIn == true ? 1 : 0.5)
    }

    private func start(_ command: Int) {
        Haptics.thunk()
        Task {
            car?.isCommandRequested = true
            car?.commandType = command
            await sendCommand(command, true, nil)
        }
    }

    // MARK: Battery health

    private var batteryHealth: some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Battery")
            ModernCard {
                VStack(spacing: 18) {
                    HStack {
                        ModernMetric(value: "\(car?.evInfo.soh ?? 0)%", caption: "State of health", icon: "heart")
                        ModernMetric(value: String(format: "%.1f kWh", car?.packKWh ?? 0), caption: "Usable capacity", icon: "battery.100")
                    }
                    HStack {
                        if car?.tcuVer != "TCU033" {
                            ModernMetric(value: "\(car?.evInfo.capBars ?? 0)/12", caption: "Capacity bars", icon: "chart.bar")
                        }
                        ModernMetric(value: "\(car?.evInfo.chargeBars ?? 0)/12", caption: "Charge bars", icon: "battery.75")
                        if car?.evInfo.isBattHeaterAvail == true {
                            ModernMetric(value: car?.evInfo.isBattHeaterStatus == true ? NSLocalizedString("On", comment: "Battery heater state") : NSLocalizedString("Off", comment: "Battery heater state"),
                                        caption: "Battery heater", icon: "thermometer.snowflake")
                        }
                    }
                }
            }
        }
    }

    // MARK: Recent sessions

    @ViewBuilder
    private var recentSessions: some View {
        if !sessions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ModernSectionTitle(text: "Recent sessions")
                VStack(spacing: 0) {
                    ForEach(Array(sessions.prefix(6).enumerated()), id: \.offset) { index, s in
                        sessionRow(s)
                        if index < min(sessions.count, 6) - 1 {
                            Divider().overlay(ModernTheme.hairline).padding(.leading, 52)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ModernTheme.surface))
            }
        } else if loadedSessions {
            EmptyView()
        }
    }

    private func sessionRow(_ s: CRMChargeHistory) -> some View {
        let addedKWh: Double? = {
            guard let a = s.gidsStart, let b = s.gidsEnd, b > a else { return nil }
            return Double(b - a) * 80 / 1000
        }()
        let minutes = Int(s.endTime.timeIntervalSince(s.startTime) / 60)
        return HStack(spacing: 14) {
            Image(systemName: s.chargingType == 3 ? "bolt.circle" : "ev.plug.ac.type.2")
                .font(.system(size: 20, weight: .light))
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.startTime.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    .font(.system(size: 15, weight: .medium))
                Text("\(s.chargingTypeLabel) · \(formatMinutes(max(0, minutes)))")
                    .font(.caption)
                    .foregroundStyle(ModernTheme.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let addedKWh {
                    Text(String(format: "+%.1f kWh", addedKWh))
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(ModernTheme.charging)
                }
                if let a = s.chargeBarsStart, let b = s.chargeBarsEnd {
                    Text("\(a) → \(b) bars")
                        .font(.caption)
                        .foregroundStyle(ModernTheme.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func loadSessions() async {
        guard let vin = car?.vin else { return }
        let session = SessionBindings(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car)
        do {
            let result = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).probe.chargingHistory.get(page: nil, pageSize: 6))
            }
            sessions = result.value.results
        } catch {
            print("Charging history unavailable: \(error)")
        }
        loadedSessions = true
    }
}
