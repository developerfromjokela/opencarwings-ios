//
//  TeslaHomeView.swift
//  OpenCARWINGS
//
//  Minimal, dark, car-first home screen: status line, big car render,
//  a flat row of quick controls and a plain list of sections.
//

import SwiftUI
import RestAPI

struct TeslaHomeView: View {
    @Binding var car: RestAPI.Car?
    @Binding var pages: [HomeItemData]
    @Binding var outside: Bool
    let sendCommand: (Int, Bool, [String: AnyJSON]?) async -> Void

    var body: some View {
        VStack(spacing: 0) {
            TeslaStatusLine(car: $car)
                .padding(.horizontal, 24)
                .padding(.top, 4)

            TeslaCarStage(car: $car)
                .padding(.top, 8)

            ActionBar(inToolbar: false, sendCommand: sendCommand, car: $car)
                .environment(\.teslaActionStyle, true)
                .padding(.horizontal, 8)

            if car?.tcuType == .ficosa2016 && car?.tcuVer == "TCU033" {
                Label(
                    formatTemp(Measurement(value: car?.evInfo.cabinTemp ?? 0.0, unit: .celsius), true),
                    systemImage: "thermometer.medium"
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.bottom, 8)
            }

            VStack(spacing: 0) {
                ForEach(pages, id: \.text) { page in
                    TeslaRow(item: page, ctxOut: $outside)
                    Divider().padding(.leading, 64).opacity(0.5)
                }
            }
            .padding(.top, 8)

            CarInfoBlock(car: $car)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 40)
        }
    }
}

// MARK: - Status line ("▮▮▮▯ 142 km · Parked")

struct TeslaStatusLine: View {
    @Binding var car: RestAPI.Car?

    private var soc: Double {
        car?.evInfo.socDisplay ?? car?.evInfo.soc ?? 0.0
    }

    private var isCharging: Bool {
        car?.evInfo.isCharging == true || car?.evInfo.isQuickCharging == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                TeslaBatteryGauge(level: soc / 100.0, charging: isCharging)
                    .frame(width: 34, height: 15)

                Text(formatDistance(Measurement(value: Double(car?.evInfo.rangeAcoff ?? 0), unit: UnitLength.kilometers)))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())

                Text(formatPercentageValue(value: soc))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Spacer()
            }

            HStack(spacing: 6) {
                if car?.isCommandRequested == true {
                    ProgressView().controlSize(.mini)
                }
                Text(PageHeader(selectedCar: $car).statusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let acOn = car?.evInfo.rangeAcon, acOn > 0 {
                    Text("·").foregroundStyle(.tertiary)
                    Image(systemName: "fanblades.fill")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(formatDistance(Measurement(value: Double(acOn), unit: UnitLength.kilometers)))
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
        }
    }
}

struct TeslaBatteryGauge: View {
    var level: Double
    var charging: Bool

    private var fillColor: Color {
        if charging { return .green }
        if level < 0.2 { return .red }
        return .primary
    }

    var body: some View {
        GeometryReader { geo in
            let clamped = min(max(level, 0), 1)
            HStack(spacing: 1.5) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3.5)
                        .stroke(Color.primary.opacity(0.45), lineWidth: 1.2)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(fillColor)
                        .frame(width: max(0, (geo.size.width - 6) * clamped))
                        .padding(2)
                    if charging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: geo.size.height * 0.6, weight: .bold))
                            .foregroundStyle(Color(uiColor: .systemBackground))
                            .frame(maxWidth: .infinity)
                    }
                }
                Capsule()
                    .fill(Color.primary.opacity(0.45))
                    .frame(width: 2, height: geo.size.height * 0.4)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: level)
    }
}

// MARK: - Car on a lit "floor"

struct TeslaCarStage: View {
    @Binding var car: RestAPI.Car?

    var body: some View {
        ZStack(alignment: .bottom) {
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [Color.primary.opacity(0.18), .clear],
                        center: .center, startRadius: 0, endRadius: 180
                    )
                )
                .frame(height: 60)
                .padding(.horizontal, 30)
                .offset(y: -18)

            CarRendering(car: $car, height: 210)
                .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Plain list row

struct TeslaRow: View {
    var item: HomeItemData
    @Binding var ctxOut: Bool
    @State private var isActive = false

    var body: some View {
        NavigationLink(destination: AnyView(item.destination), isActive: $isActive) {
            HStack(spacing: 16) {
                Image(systemName: item.icon)
                    .font(.system(size: 19, weight: .regular))
                    .frame(width: 28)
                    .foregroundStyle(Color.primary.opacity(0.9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(item.text))
                        .font(.system(size: 17, weight: .medium))
                    if let sub = item.subText, !sub.isEmpty {
                        Text(LocalizedStringKey(sub))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onChange(of: isActive) { _, value in
            ctxOut = value
        }
    }
}
