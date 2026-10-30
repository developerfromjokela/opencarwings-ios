//
//  ChargeHistoryRow.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 26.10.2026.
//

import SwiftUI
import RestAPI
import MapKit

struct ChargeHistoryRow: View {
    let charge: CRMChargeHistory
    @State private var expanded = false
    @State private var showMap = false

    // MARK: Derived Values

    private var isFast: Bool { charge.chargingType == 2 }

    private var typeLabel: String {
        let label = charge.chargingTypeLabel
        return Int(label) == nil ? label : "Unknown"
    }

    private var duration: String {
        let f = DateComponentsFormatter()
        f.allowedUnits = [.hour, .minute]
        f.unitsStyle = .abbreviated
        return f.string(from: charge.startTime, to: charge.endTime) ?? "–"
    }

    private var gidDelta: Int? {
        guard let s = charge.gidsStart, let e = charge.gidsEnd else { return nil }
        return e - s
    }

    private var coordinate: CLLocationCoordinate2D? {
        guard let lat = charge.latitude, let lon = charge.longitude,
              !(lat == 0 && lon == 0) else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private func temp(_ v: Int?) -> Double? {
        guard let v, v > -40 else { return nil }
        return Double(v)
    }

    private var hasCellData: Bool {
        temp(charge.battAvgTempStart) != nil
    }

    // MARK: Body

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            headerRow
            Divider()
                .background(Color(.separator).opacity(0.4))
            if charge.chargeBarsStart != nil || charge.chargeBarsEnd != nil {
                ChargeBars(startBars: charge.chargeBarsStart, endBars: charge.chargeBarsEnd)
                Divider()
                    .background(Color(.separator).opacity(0.4))
            }

            gidsLine

            if hasCellData || charge.chargesWhileIgnoff != nil {
                VStack(spacing: 12) {
                    Divider()
                        .background(Color(.separator).opacity(0.4))

                    Button {
                        withAnimation(.snappy(duration: 0.3)) { expanded.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "battery.100.bolt")
                                .font(.caption.bold())
                                .foregroundStyle(.green)
                            
                            Text(expanded ? "Hide Battery Details" : "Battery Details")
                                .font(.caption.weight(.semibold))
                            
                            Spacer()
                            
                            Image(systemName: "chevron.down")
                                .font(.caption2.bold())
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)

                    if expanded {
                        details
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
                .shadow(color: Color.black.opacity(0.04), radius: 8, x: 0, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.primary.opacity(0.05), lineWidth: 1)
        )
        .sheet(isPresented: $showMap) {
            if let coordinate {
                ChargeMapSheet(
                    title: charge.startTime.formatted(date: .abbreviated, time: .shortened),
                    coordinate: coordinate
                )
            }
        }
    }

    // MARK: Header

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 14) {
            if let coordinate {
                Button { showMap = true } label: {
                    MapThumb(coordinate: coordinate)
                        .frame(width: 68, height: 68)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        )
                }
                .buttonStyle(ScaleButtonStyle())
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(.tertiarySystemFill))
                    Image(systemName: "mappin.slash")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .frame(width: 68, height: 68)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: isFast ? "bolt.fill" : "powerplug.fill")
                        .font(.caption2.bold())
                        .foregroundStyle(isFast ? .orange : .green)
                    
                    Text(typeLabel.uppercased())
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(isFast ? .orange : .green)
                        .tracking(0.5)
                }

                Text(charge.startTime.formatted(date: .abbreviated, time: .shortened))
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text("\(duration) · ends \(charge.endTime.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 1) {
                Text(fmt(charge.powerConsumption, digits: 1))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.green)

                Text("kWh")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.green.opacity(0.08))
            )
        }
    }

    private var gidsLine: some View {
        HStack {
            HStack(spacing: 4) {
                Image(systemName: "chart.bar.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("Energy (GID):")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("\(fmt(charge.gidsStart ?? 0)) → \(fmt(charge.gidsEnd ?? 0))")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
            }

            Spacer()

            if let d = gidDelta {
                HStack(spacing: 3) {
                    Text("+\(d)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                }
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(Color.green.opacity(0.12))
                )
            }
        }
    }

    // MARK: Details

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            InfoGrid {
                if temp(charge.battAvgTempStart) != nil {
                    InfoCell(
                        "Cell Temp (Start)",
                        tempTriple(charge.battAvgTempStart, charge.battMaxTempStart, charge.battMinTempStart),
                        icon: "thermometer.medium"
                    )
                }
                if temp(charge.battAvgTempEnd) != nil {
                    InfoCell(
                        "Cell Temp (End)",
                        tempTriple(charge.battAvgTempEnd, charge.battMaxTempEnd, charge.battMinTempEnd),
                        icon: "thermometer.high"
                    )
                }
                InfoCell(
                    "Cell Voltage (Avg/Max/Min)",
                    "\(fmt(charge.battAvgCellVoltStart, digits: 2)) / \(fmt(charge.battMaxCellVoltStart, digits: 2)) / \(fmt(charge.battMinCellVoltStart, digits: 2)) V",
                    icon: "bolt.horizontal.fill"
                )
                if let n = charge.chargesWhileIgnoff {
                    InfoCell(
                        "Charges (Ign. Off)",
                        "\(n)",
                        icon: "bolt.badge.clock"
                    )
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.tertiarySystemGroupedBackground))
        )
    }

    private func tempTriple(_ a: Int?, _ b: Int?, _ c: Int?) -> String {
        [a, b, c].map { temp($0).map { String(Int($0)) } ?? "–" }.joined(separator: " / ") + " °C"
    }
}

// MARK: - 12-Segment Charge Bar

private struct ChargeBars: View {
    let startBars: Int?
    let endBars: Int?

    var body: some View {
        if let s = startBars, let e = endBars {
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(0..<12, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(color(i, s, e))
                            .frame(height: 8)
                    }
                }

                HStack {
                    HStack(spacing: 4) {
                        Text("START:")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.tertiary)
                        Text("\(s)/12 bars")
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                    }

                    Spacer()

                    HStack(spacing: 4) {
                        Text("END:")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.tertiary)
                        Text("\(e)/12 bars")
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(.secondary)
            }
        }
    }

    private func color(_ i: Int, _ s: Int, _ e: Int) -> Color {
        if i < s { return Color.blue }
        if i < e { return Color.green }
        return Color(.tertiarySystemFill)
    }
}

// MARK: - Map Thumbnail

private struct MapThumb: View {
    let coordinate: CLLocationCoordinate2D
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                Image(systemName: "bolt.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.white, .green)
                    .shadow(radius: 2)
            } else {
                Color(.tertiarySystemFill)
            }
        }
        .task(id: "\(coordinate.latitude),\(coordinate.longitude)") {
            let opts = MKMapSnapshotter.Options()
            opts.region = MKCoordinateRegion(
                center: coordinate,
                latitudinalMeters: 1500,
                longitudinalMeters: 1500
            )
            opts.size = CGSize(width: 128, height: 128)
            opts.scale = UIScreen.main.scale
            let imgData = try? await MKMapSnapshotter(options: opts).start().image
            withAnimation {
                image = imgData
            }
        }
    }
}

// MARK: - Charge Map Sheet

struct ChargeMapSheet: View {
    let title: String
    let coordinate: CLLocationCoordinate2D
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Map(initialPosition: .region(MKCoordinateRegion(
                center: coordinate,
                latitudinalMeters: 1500, longitudinalMeters: 1500))
            ) {
                Marker("Charging", systemImage: "bolt.fill", coordinate: coordinate)
                    .tint(.green)
            }
            .mapControls {
                MapCompass()
                MapScaleView()
                MapUserLocationButton()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(action: openInMaps) {
                        Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func openInMaps() {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = "Charging location"
        item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
        ])
    }
}

public struct ScaleButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(.interactiveSpring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
