//
//  EVInfoView.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 30.4.2025.
//

import SwiftUI
import RestAPI


// tyre pressures from the latest trip record, in kPa
struct TripTyres {
    let kpa: [Double]
    let date: Date
}

extension CRMTrip {
    // the trip keeps the raw tcu byte, a quarter psi per step, not psi as the api title says.
    // 63 is what the car sends for a wheel whose sensor it has not heard (e.g. wheels without tpms)
    private var rawTyres: [Int] { [tpmsFl ?? 0, tpmsFr ?? 0, tpmsRl ?? 0, tpmsRr ?? 0] }

    // per wheel, whether the sensor was heard. nil when the trip has no tyre data at all
    var tyreSignal: [Bool]? {
        let raw = rawTyres
        guard raw.contains(where: { $0 > 0 }) else { return nil }
        return raw.map { $0 > 0 && $0 != 63 }
    }

    var tyresKpa: [Double]? {
        guard let signal = tyreSignal, signal.contains(true) else { return nil }
        return zip(rawTyres, signal).map { raw, heard in heard ? Double(raw) / 4 * 6.89476 : 0 }
    }
}

// MARK: - Root screen

struct VehicleHealthView: View {
    @Binding var car: Car?
    var tripTyres: TripTyres? = nil

    @Environment(\.dismiss) private var dismiss

    private enum Tab: String, CaseIterable, Identifiable {
        case tirePressure = "tpms"
        case dtcCodes = "dtc"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .tirePressure: return "tire"
            case .dtcCodes: return "exclamationmark.warninglight.fill"
            }
        }
    }

    @State private var selectedTab: Tab = .tirePressure


    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selectedTab) {
                TirePressureTab(car: $car, tripTyres: tripTyres)
                    .tabItem {
                        Label(LocalizedStringKey("Tire Pressure"), systemImage: Tab.tirePressure.icon)
                    }
                    .tag(Tab.tirePressure)

                DTCCodesTab(car: $car)
                    .tabItem {
                        Label(LocalizedStringKey("DTC Codes"), systemImage: Tab.dtcCodes.icon)
                    }
                    .tag(Tab.dtcCodes)
            }

        }.navigationTitle(Text("Vehicle Health"))
    }
}

// MARK: - Tire Pressure Tab

private struct TirePressureTab: View {
    @Binding var car: Car?
    var tripTyres: TripTyres?

    // the health report often comes without tpms values, the trip records have them
    private var healthTyres: [Double]? {
        guard let h = car?.vehHealth else { return nil }
        let values = [h.tpmsFl ?? 0, h.tpmsFr ?? 0, h.tpmsRl ?? 0, h.tpmsRr ?? 0]
        return values.reduce(0, +) > 0 ? values : nil
    }

    private var tyres: [Double] { healthTyres ?? tripTyres?.kpa ?? [0, 0, 0, 0] }

    private var timestampText: String {
        if healthTyres == nil, let date = tripTyres?.date {
            return String(format: NSLocalizedString("From the last trip, %@", comment: "Tyre pressure source"),
                          DateUtils.formatToLocalDate(date) ?? "--")
        }
        return DateUtils.formatToLocalDate(car?.vehHealth?.lastUpdated) ?? "--"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                HStack(spacing: 6) {
                    Text(timestampText)
                        .font(.system(size: 15, weight: .medium))
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 12)

            GeometryReader { geo in
                ZStack {
                    Image("o_"+(car?.color?.rawValue ?? "l_vividblue"))
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width * 0.50)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    pressureLabel(tyres[0], alignment: .topLeading, geo: geo)
                    pressureLabel(tyres[1], alignment: .topTrailing, geo: geo)
                    pressureLabel(tyres[2], alignment: .bottomLeading, geo: geo)
                    pressureLabel(tyres[3], alignment: .bottomTrailing, geo: geo)
                    
                    // TPMS warning telltale
                    if car?.vehHealth?.isTpmsLight == true {
                        Image(systemName: "exclamationmark.tirepressure")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.yellow)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(.top, 36)
                            .padding(.leading, 4)
                    }

                    // Center glass info card
                    if #available(iOS 26.0, *) {
                        infoCard
                            .position(x: geo.size.width / 2, y: geo.size.height * 0.42)
                    } else {
                        infoCardOld
                            .position(x: geo.size.width / 2, y: geo.size.height * 0.42)
                    }
                }
            }
            .padding(.horizontal, 12)
        }
    }

    @available(iOS 26.0, *)
    private var infoCard: some View {
        var mileage: String = "--"
        if (car?.vehHealth?.mileage ?? 0 > 0) {
            mileage = formatDistance(Measurement(value: Double(car?.vehHealth?.mileage ?? 0), unit: UnitLength.kilometers))
        }
        return VStack(spacing: 10) {
            Text("Mileage: \(mileage)")
                .font(.system(size: 17, weight: .medium))
            Text("Maintenance Alert: \(car?.vehHealth?.isMaintenanceAlert == true ? "Yes" : "No")")
                .font(.system(size: 17, weight: .medium))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }
    
    private var infoCardOld: some View {
        var mileage: String = "--"
        if (car?.vehHealth?.mileage ?? 0 > 0) {
            mileage = formatDistance(Measurement(value: Double(car?.vehHealth?.mileage ?? 0), unit: UnitLength.kilometers))
        }
        return VStack(spacing: 10) {
            Text("Mileage: \(mileage)")
                .font(.system(size: 17, weight: .medium))
            Text("Maintenance Alert: \(car?.vehHealth?.isMaintenanceAlert == true ? "Yes" : "No")")
                .font(.system(size: 17, weight: .medium))
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    private func pressureLabel(_ value: Double, alignment: Alignment, geo: GeometryProxy) -> some View {
        
        Text(value > 0 ? convertTirePressure(valueKpa: value) : "–")
            .font(.system(size: 22, weight: .semibold))
            .frame(
                maxWidth: .infinity, maxHeight: .infinity,
                alignment: alignment
            )
            .padding(alignment == .topLeading || alignment == .bottomLeading ? .leading : .trailing, 8)
            .padding(alignment == .topLeading || alignment == .topTrailing ? .top : .bottom, 8)
    }
}

// MARK: - DTC Codes Tab

private struct DTCCodesTab: View {
    @Binding var car: Car?

    private var codes: [DTC_Code] {
        (car?.vehHealth?.dtcLong ?? []) + (car?.vehHealth?.dtcShort ?? [])
    }

    var body: some View {
        Group {
            if codes.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(codes) { dtc in
                            DTCRow(dtc: dtc)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 36))
                .foregroundStyle(.green)
            Text(LocalizedStringKey("No fault codes reported"))
                .font(.system(size: 16, weight: .medium))
        }
    }
}

private struct DTCRow: View {
    let dtc: DTC_Code

    var body: some View {
        if #available(iOS 26.0, *) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(dtc.ecuLabel ?? String(format: NSLocalizedString("ECU %04X", comment: "DTC Code ECU ID"), dtc.ecuId))
                        .font(.system(size: 19, weight: .semibold))
                        .textSelection(.enabled)
                    Text(dtc.codeLabel)
                        .font(.system(size: 16, weight: .regular))
                        .textSelection(.enabled)
                }
                Spacer()
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 18)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(dtc.ecuLabel ?? String(format: NSLocalizedString("ECU %04X", comment: "DTC Code ECU ID"), dtc.ecuId))
                        .font(.system(size: 19, weight: .semibold))
                        .textSelection(.enabled)
                    Text(dtc.codeLabel)
                        .font(.system(size: 16, weight: .regular))
                        .textSelection(.enabled)
                }
                Spacer()
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 18)
        }
    }
}
