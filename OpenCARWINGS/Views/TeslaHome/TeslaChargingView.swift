//
//  TeslaChargingView.swift
//  OpenCARWINGS
//
//  Charge level bar, time remaining, start buttons, battery health and the
//  most recent charging sessions from the probe (CRM) data.
//

import SwiftUI
import RestAPI
import Get

struct TeslaChargingView: View {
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
        .background(TeslaTheme.background.ignoresSafeArea())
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
            Text(statusLine)
                .font(.subheadline)
                .foregroundStyle(charging ? TeslaTheme.charging : TeslaTheme.secondary)
            Text(formatDistance(Measurement(value: Double(car?.evInfo.rangeAcoff ?? 0), unit: UnitLength.kilometers)) + " " + NSLocalizedString("estimated range", comment: ""))
                .font(.footnote)
                .foregroundStyle(TeslaTheme.tertiary)
        }
        .padding(.top, 12)
        .padding(.horizontal, 8)
    }

    private var statusLine: String {
        guard let car else { return "" }
        if car.evInfo.isChargingInterrupted == true { return NSLocalizedString("Charging Interrupted", comment: "") }
        if car.evInfo.isQuickCharging == true { return NSLocalizedString("Quick-charging", comment: "") }
        if car.evInfo.isCharging == true {
            if let m = car.chargeMinutesLeft {
                return String(format: NSLocalizedString("Charging · %@ remaining", comment: ""), formatMinutes(m))
            }
            return NSLocalizedString("Charging", comment: "")
        }
        if car.evInfo.isChargeFinish == true { return NSLocalizedString("Charging complete", comment: "") }
        if car.evInfo.isPluggedIn == true {
            return car.evInfo.isPowerAvailable == true
                ? NSLocalizedString("Plugged in · ready to charge", comment: "")
                : NSLocalizedString("Plugged in · no power", comment: "")
        }
        return NSLocalizedString("Not plugged in", comment: "")
    }

    // MARK: Charge bar

    private var chargeBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(TeslaTheme.surface)
                    Capsule()
                        .fill(LinearGradient(colors: charging
                                             ? [TeslaTheme.charging.opacity(0.7), TeslaTheme.charging]
                                             : [Color.white.opacity(0.65), .white],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(14, w * min(soc, 100) / 100))
                        .overlay(alignment: .trailing) {
                            if charging {
                                ChargingShimmer().clipShape(Capsule())
                            }
                        }
                    // 80 % marker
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
            .foregroundStyle(TeslaTheme.tertiary)
        }
        .animation(.easeInOut(duration: 0.5), value: soc)
    }

    // MARK: Actions

    private var actions: some View {
        HStack(spacing: 12) {
            TeslaControlTile(icon: "bolt.fill", title: "Charge to 100%",
                             subtitle: charging ? LocalizedStringKey("Charging") : nil,
                             isOn: charging, isLoading: car?.isBusy(2) == true,
                             tint: TeslaTheme.charging) {
                start(2)
            }
            .disabled(charging || car?.evInfo.isPluggedIn != true)
            if car?.supports(6) == true {
                TeslaControlTile(icon: "bolt.badge.checkmark", title: "Charge to 80%",
                                 subtitle: "Kinder to the battery",
                                 isLoading: car?.isBusy(6) == true,
                                 tint: TeslaTheme.charging) {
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
            TeslaSectionTitle(text: "Battery")
            TeslaCard {
                VStack(spacing: 18) {
                    HStack {
                        TeslaMetric(value: "\(car?.evInfo.soh ?? 0)%", caption: "State of health", icon: "heart")
                        TeslaMetric(value: String(format: "%.1f kWh", car?.packKWh ?? 0), caption: "Usable capacity", icon: "battery.100")
                    }
                    HStack {
                        if car?.tcuVer != "TCU033" {
                            TeslaMetric(value: "\(car?.evInfo.capBars ?? 0)/12", caption: "Capacity bars", icon: "chart.bar")
                        }
                        TeslaMetric(value: "\(car?.evInfo.chargeBars ?? 0)/12", caption: "Charge bars", icon: "battery.75")
                        if car?.evInfo.isBattHeaterAvail == true {
                            TeslaMetric(value: car?.evInfo.isBattHeaterStatus == true ? NSLocalizedString("On", comment: "") : NSLocalizedString("Off", comment: ""),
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
                TeslaSectionTitle(text: "Recent sessions")
                VStack(spacing: 0) {
                    ForEach(Array(sessions.prefix(6).enumerated()), id: \.offset) { index, s in
                        sessionRow(s)
                        if index < min(sessions.count, 6) - 1 {
                            Divider().overlay(TeslaTheme.hairline).padding(.leading, 52)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(TeslaTheme.surface))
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
                    .foregroundStyle(TeslaTheme.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let addedKWh {
                    Text(String(format: "+%.1f kWh", addedKWh))
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(TeslaTheme.charging)
                }
                if let a = s.chargeBarsStart, let b = s.chargeBarsEnd {
                    Text("\(a) → \(b) bars")
                        .font(.caption)
                        .foregroundStyle(TeslaTheme.secondary)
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

/// Soft light sweeping across the charge bar while charging.
private struct ChargingShimmer: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        GeometryReader { geo in
            LinearGradient(colors: [.clear, .white.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: geo.size.width * 0.35)
                .offset(x: phase * geo.size.width)
        }
        .onAppear {
            withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
                phase = 1.2
            }
        }
        .allowsHitTesting(false)
    }
}
