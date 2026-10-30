//
//  ChargePlug.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 30.10.2026.
//

import SwiftUI
import RestAPI
import MapKit

struct ChargePlug: View {
    let record: CRMChargeRecord
    @State private var showMap = false

    // MARK: Computed Properties

    private var coordinate: CLLocationCoordinate2D? {
        guard let lat = record.latitude, let lon = record.longitude,
              !(lat == 0 && lon == 0) else { return nil }
        let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        return CLLocationCoordinate2DIsValid(c) ? c : nil
    }

    /// Same rule as the template: type 2 is the "ev_station" case
    private var isQuickCharge: Bool { record.chargeType == 2 }

    private var chargeTypeIcon: String {
        isQuickCharge ? "ev.charger" : "powerplug"
    }

    private var startText: String {
        record.startTime.formatted(date: .abbreviated, time: .shortened)
    }

    private var endText: String {
        record.endTime.formatted(date: .abbreviated, time: .shortened)
    }

    // MARK: Main Body

    var body: some View {
        VStack(spacing: 0) {
            mapPreview

            VStack(alignment: .leading, spacing: 12) {
                header
                Divider()
                infoRows
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .sheet(isPresented: $showMap) {
            if let coordinate {
                LocationSheet(
                    title: startText,
                    coordinate: coordinate,
                    heading: nil,
                    markerLabel: "Charging",
                    markerIcon: "bolt.fill",
                    tint: .green
                )
            }
        }
    }

    // MARK: Map preview

    @ViewBuilder
    private var mapPreview: some View {
        if let coordinate {
            Button {
                showMap = true
            } label: {
                HeadingMapThumb(coordinate: coordinate, heading: nil)
                    .frame(height: 150)
                    .frame(maxWidth: .infinity)
                    .clipped()
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(startText)
                .font(.headline)
            Text("Charging cable unplugged: \(endText)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Info rows

    private var infoRows: some View {
        VStack(spacing: 8) {
            if let count = record.chargeCount {
                infoRow("Charge count", "\(count)", icon: "clock.arrow.circlepath")
            }
        }
    }

    private func infoRow(_ title: String, _ value: String, icon: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .monospacedDigit()
        }
        .font(.subheadline)
    }
}
