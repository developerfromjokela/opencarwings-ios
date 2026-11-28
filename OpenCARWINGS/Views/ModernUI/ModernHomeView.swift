//
//  ModernHomeView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import SwiftUI
import MapKit
import RestAPI

struct ModernHomeView: View {
    @Binding var car: RestAPI.Car?
    @Binding var pages: [HomeItemData]
    @Binding var outside: Bool
    let session: SessionBindings
    let sendCommand: SendCommand

    var body: some View {
        VStack(spacing: 0) {
            ModernStatusLine(car: $car, session: session)
                .padding(.horizontal, 24)
                .padding(.top, 4)

            ModernCarStage(car: $car)
                .padding(.top, 4)

            ModernQuickControls(car: $car, sendCommand: sendCommand)
                .padding(.horizontal, 24)
                .padding(.bottom, 20)

            if let locationPage = pages.first(where: { $0.text == "Location" }), let car, car.hasValidLocation {
                ModernMapCard(car: car, destination: locationPage.destination, address: locationPage.subText, ctxOut: $outside)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            VStack(spacing: 0) {
                ForEach(pages.filter { $0.text != "Location" }, id: \.text) { page in
                    ModernRow(item: page, ctxOut: $outside)
                }
            }
            .padding(.top, 4)

            if let car {
                VStack(spacing: 4) {
                    Text("Nissan \(car.modelName)")
                        .font(.footnote.weight(.medium))
                    Text(car.vin)
                        .font(.caption2.monospaced())
                    Text(formatDistance(Measurement(value: Double(car.odometer ?? 0), unit: UnitLength.kilometers)))
                        .font(.caption2)
                }
                .foregroundStyle(ModernTheme.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.top, 28)
                .padding(.bottom, 40)
            }
        }
    }
}

// MARK: - Status line ("▮▮▮▯ 142 km · Parked · Updated 4 min ago")

struct ModernStatusLine: View {
    @Binding var car: RestAPI.Car?
    let session: SessionBindings

    @State private var batteryTemp: Double? = nil

    private var cabinTemp: Double? {
        guard car?.tcuVer == "TCU033" else { return nil }
        return car?.evInfo.cabinTemp
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                ModernBatteryGauge(level: (car?.socValue ?? 0) / 100.0, charging: car?.isChargingNow == true, showsPercent: true)
                    .frame(width: 58, height: 26)
                    .accessibilityElement()
                    .accessibilityLabel(Text(formatPercentageValue(value: car?.socValue ?? 0)))

                Text(formatDistance(Measurement(value: Double(car?.evInfo.rangeAcoff ?? 0), unit: UnitLength.kilometers)))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())

                if let cabinTemp {
                    ModernTempChip(icon: "thermometer.medium", celsius: cabinTemp, label: "Cabin temperature")
                }

                if let batteryTemp {
                    ModernTempChip(icon: "minus.plus.batteryblock", celsius: batteryTemp, label: "Battery temperature")
                }

                Spacer()

                NoticeButton()
            }

            HStack(spacing: 6) {
                if car?.isCommandRequested == true {
                    ProgressView().controlSize(.mini).tint(.white)
                    Text(car?.commandTypeDisplay ?? "")
                        .font(.subheadline)
                        .foregroundStyle(ModernTheme.secondary)
                        .lineLimit(1)
                } else {
                    Text(PageHeader(selectedCar: $car).statusText)
                        .font(.subheadline)
                        .foregroundStyle(car?.isChargingNow == true ? ModernTheme.charging : ModernTheme.secondary)
                    if let updated = relativeTime(car?.lastConnection) {
                        Text("·").foregroundStyle(ModernTheme.tertiary)
                        Text(updated)
                            .font(.subheadline)
                            .foregroundStyle(ModernTheme.tertiary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .task(id: car?.lastConnection) { await loadBatteryTemp() }
    }

    private func loadBatteryTemp() async {
        guard let vin = car?.vin else { return }
        var readings: [(at: Date, celsius: Double)] = []
        if let trips = try? await session.authorized({ client in
            try await client.send(Paths.api.car.vin(vin).probe.trips.get(page: nil, pageSize: 5)).value.results
        }) {
            readings += trips.compactMap { t in t.bdaAvgTempEnd.map { (at: t.endTs, celsius: $0) } }
        }
        if let charges = try? await session.authorized({ client in
            try await client.send(Paths.api.car.vin(vin).probe.chargingHistory.get(page: nil, pageSize: 5)).value.results
        }) {
            readings += charges.compactMap { c in c.battAvgTempEnd.map { (at: c.endTime, celsius: Double($0)) } }
        }
        let valid = readings.filter { $0.celsius > -40 && $0.celsius < 87.5 }
        batteryTemp = valid.max { $0.at < $1.at }?.celsius
    }
}

// Under 0 °C blue, 0–23 °C green, 24 °C and up red.
struct ModernTempChip: View {
    let icon: String
    let celsius: Double
    let label: LocalizedStringKey

    private var color: Color {
        let rounded = celsius.rounded()
        if rounded < 0 { return ModernTheme.active }
        if rounded < 24 { return ModernTheme.charging }
        return ModernTheme.warning
    }

    private var text: String { formatTemp(Measurement(value: celsius.rounded(), unit: .celsius)) }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
            Text(text)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .monospacedDigit()
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(text))
    }
}

struct ModernBatteryGauge: View {
    var level: Double
    var charging: Bool
    var showsPercent = false

    private var fillColor: Color {
        showsPercent ? BatteryLevel.homeColor(soc: level * 100, charging: charging)
                     : BatteryLevel.color(soc: level * 100, charging: charging)
    }

    var body: some View {
        GeometryReader { geo in
            let clamped = min(max(level, 0), 1)
            let h = geo.size.height
            // Body is the width minus the 2 pt cap and 1.5 pt gap, the fill sits 2 pt inside it
            let fillWidth = max(0, (geo.size.width - 3.5 - 4) * clamped)
            HStack(spacing: 1.5) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: h * 0.24)
                        .stroke(Color.white.opacity(0.45), lineWidth: 1.2)
                    RoundedRectangle(cornerRadius: h * 0.14)
                        .fill(fillColor)
                        .overlay {
                            if charging { ChargeSweep(duration: 1.8) }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: h * 0.14))
                        .frame(width: fillWidth)
                        .padding(2)
                    if showsPercent {
                        // White over the empty part, black over the fill
                        label(h).foregroundStyle(.white)
                        label(h).foregroundStyle(.black)
                            .mask(alignment: .leading) {
                                Rectangle().frame(width: fillWidth + 2)
                            }
                    } else if charging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: h * 0.6, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                    }
                }
                Capsule()
                    .fill(Color.white.opacity(0.45))
                    .frame(width: 2, height: h * 0.4)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: level)
        .animation(.easeInOut(duration: 0.4), value: charging)
    }

    private func label(_ h: CGFloat) -> some View {
        HStack(spacing: 1) {
            if charging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: h * 0.46, weight: .bold))
            }
            Text("\(Int((level * 100).rounded()))")
                .font(.system(size: h * 0.62, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(verbatim: "%")
                .font(.system(size: h * 0.42, weight: .bold, design: .rounded))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Car on a lit "floor"

struct ModernCarStage: View {
    @Binding var car: RestAPI.Car?

    var body: some View {
        ZStack(alignment: .bottom) {
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [Color.white.opacity(0.16), .clear],
                        center: .center, startRadius: 0, endRadius: 190
                    )
                )
                .frame(height: 64)
                .padding(.horizontal, 24)
                .offset(y: -16)

            if car?.isChargingNow == true {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [ModernTheme.charging.opacity(0.22), .clear],
                            center: .center, startRadius: 0, endRadius: 160
                        )
                    )
                    .frame(height: 50)
                    .padding(.horizontal, 50)
                    .offset(y: -20)
                    .transition(.opacity)
            }

            CarRendering(car: $car, height: 220)
                .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: 0.6), value: car?.isChargingNow)
    }
}

// MARK: - Four quick controls: lock · climate · charge · flash

struct ModernQuickControls: View {
    @Binding var car: RestAPI.Car?
    let sendCommand: SendCommand

    @State private var showLockSheet = false
    @State private var showHornConfirm = false
    @State private var showChargeOptions = false

    var body: some View {
        HStack {
            if car?.supports(7) == true || car?.supports(8) == true {
                quickButton("lock", busy: car?.isBusy(7, 8) == true) {
                    showLockSheet = true
                }
                .confirmationDialog(Text("Doors"), isPresented: $showLockSheet, titleVisibility: .visible) {
                    if car?.supports(8) == true {
                        Button("Lock") { run(8) }
                    }
                    if car?.supports(7) == true {
                        Button("Unlock") { run(7) }
                    }
                    Button("Cancel", role: .cancel) {}
                }
                Spacer()
            }

            quickButton("fan", isOn: car?.isClimateOn == true, busy: car?.isBusy(3, 4) == true, spin: car?.isClimateOn == true) {
                run(car?.isClimateOn == true ? 4 : 3)
            }

            Spacer()

            quickButton(car?.evInfo.isPluggedIn == true ? "ev.plug.ac.type.2" : "bolt",
                        isOn: car?.isChargingNow == true,
                        tint: ModernTheme.charging,
                        busy: car?.isBusy(2, 6) == true) {
                guard car?.isChargingNow != true else { return }
                if car?.supports(6) == true {
                    showChargeOptions = true
                } else {
                    run(2)
                }
            }
            .confirmationDialog(Text("Start charging"), isPresented: $showChargeOptions, titleVisibility: .visible) {
                Button("Charging to 100%") { run(2) }
                Button("Charging to 80%") { run(6) }
                Button("Cancel", role: .cancel) {}
            }

            if car?.supports(11) == true {
                Spacer()
                quickButton("light.beacon.max", busy: car?.isBusy(11) == true) {
                    showHornConfirm = true
                }
                .confirmationDialog(Text("Horn & Lights"), isPresented: $showHornConfirm, titleVisibility: .visible) {
                    Button("Flash & honk") { run(11) }
                    Button("Cancel", role: .cancel) {}
                }
            }
        }
        .disabled(car == nil)
    }

    private func run(_ command: Int) {
        Haptics.thunk()
        Task {
            car?.isCommandRequested = true
            car?.commandType = command
            await sendCommand(command, false, nil)
        }
    }

    private func quickButton(_ icon: String, isOn: Bool = false, tint: Color = ModernTheme.active, busy: Bool, spin: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(isOn ? tint.opacity(0.18) : Color.white.opacity(0.06))
                if busy {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(isOn ? tint : .white)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .animation(spin ? .linear(duration: 1.4).repeatForever(autoreverses: false) : .default, value: spin)
                }
            }
            .frame(width: 58, height: 58)
            .contentShape(Circle())
        }
        .buttonStyle(ModernPressStyle())
        .disabled(car?.isCommandRequested == true)
    }
}

// MARK: - Map card

extension Car {
    var coordinate: CLLocationCoordinate2D? {
        guard let lat = Double(location.lat ?? ""), let lon = Double(location.lon ?? ""),
              !(lat == 0 && lon == 0) else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
    var hasValidLocation: Bool { coordinate != nil }
}

struct ModernMapCard: View {
    let car: RestAPI.Car
    let destination: any View
    let address: String?
    @Binding var ctxOut: Bool
    @State private var isActive = false

    var body: some View {
        NavigationLink(destination: AnyView(destination), isActive: $isActive) {
            VStack(alignment: .leading, spacing: 0) {
                if let coord = car.coordinate {
                    Map(initialPosition: .region(MKCoordinateRegion(center: coord, latitudinalMeters: 700, longitudinalMeters: 700))) {
                        Annotation("", coordinate: coord) {
                            ZStack {
                                Circle().fill(ModernTheme.active.opacity(0.25)).frame(width: 34, height: 34)
                                Circle().fill(ModernTheme.active).frame(width: 14, height: 14)
                                    .overlay(Circle().stroke(.white, lineWidth: 2))
                            }
                        }
                    }
                    .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
                    .allowsHitTesting(false)
                    .frame(height: 130)
                    .id("\(coord.latitude),\(coord.longitude)")
                }
                HStack(spacing: 12) {
                    Image(systemName: car.location.isHome == true ? "house" : "location")
                        .font(.system(size: 17, weight: .light))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Location").font(.system(size: 16, weight: .medium))
                        if let address, !address.isEmpty {
                            Text(LocalizedStringKey(address))
                                .font(.footnote)
                                .foregroundStyle(ModernTheme.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(ModernTheme.tertiary)
                }
                .padding(14)
            }
            .background(ModernTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .onChange(of: isActive) { _, value in ctxOut = value }
    }
}

// MARK: - Plain list row

struct ModernRow: View {
    var item: HomeItemData
    @Binding var ctxOut: Bool
    @State private var isActive = false

    var body: some View {
        NavigationLink(destination: AnyView(item.destination), isActive: $isActive) {
            HStack(spacing: 18) {
                Image(systemName: item.icon)
                    .font(.system(size: 20, weight: .light))
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(item.text))
                        .font(.system(size: 17, weight: .regular))
                    if let sub = item.subText, !sub.isEmpty {
                        Text(LocalizedStringKey(sub))
                            .font(.footnote)
                            .foregroundStyle(ModernTheme.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ModernTheme.tertiary)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 24)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onChange(of: isActive) { _, value in
            ctxOut = value
        }
    }
}
