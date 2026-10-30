//
//  ABSEvent.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 26.10.2026.
//

import SwiftUI
import RestAPI
import MapKit

struct ABSEvent: View {
    let record: CRMABSHistoryRecord
    @State private var showMap = false

    // MARK: Computed Properties

    private var coordinate: CLLocationCoordinate2D? {
        guard let lat = record.latitude, let lon = record.longitude,
              !(lat == 0 && lon == 0) else { return nil }
        let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        return CLLocationCoordinate2DIsValid(c) ? c : nil
    }

    private var speedLost: Double? {
        guard let s = record.vehicleSpeedStart, let e = record.vehicleSpeedEnd else { return nil }
        return s - e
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
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .sheet(isPresented: $showMap) {
            if let coordinate {
                LocationSheet(
                    title: record.timestamp.formatted(date: .abbreviated, time: .shortened),
                    coordinate: coordinate,
                    heading: record.direction,
                    markerLabel: "ABS Activated",
                    markerIcon: "exclamationmark.triangle.fill",
                    tint: .orange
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
                HeadingMapThumb(coordinate: coordinate, heading: record.direction)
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
            Text(record.timestamp.formatted(date: .abbreviated, time: .shortened))
                .font(.headline)
        }
    }

    // MARK: Info rows

    private var infoRows: some View {
        VStack(spacing: 8) {
            if let start = record.vehicleSpeedStart {
                infoRow("Entry speed", formatSpeed(start, digits: 0))
            }
            if let end = record.vehicleSpeedEnd {
                infoRow("Exit speed", formatSpeed(end, digits: 0))
            }
            if let lost = speedLost {
                infoRow("Speed lost", formatSpeed(abs(lost), digits: 0))
            }
            if let t = record.operationTime {
                infoRow("Duration", fmt(t, "s", digits: 2))
            }
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .monospacedDigit()
        }
        .font(.subheadline)
    }
}

// MARK: - Map thumbnail with heading arrow

struct HeadingMapThumb: View {
    let coordinate: CLLocationCoordinate2D
    let heading: Double?

    @State private var image: UIImage?

    var body: some View {
        // GeometryReader so the snapshot matches the actual card width
        GeometryReader { geo in
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                    HeadingArrow(heading: heading, size: 26)
                } else {
                    Color(.tertiarySystemFill)
                }
            }
            .task(id: "\(coordinate.latitude),\(coordinate.longitude),\(Int(geo.size.width))") {
                guard geo.size.width > 0, geo.size.height > 0 else { return }
                let opts = MKMapSnapshotter.Options()
                opts.region = MKCoordinateRegion(center: coordinate,
                                                 latitudinalMeters: 400,
                                                 longitudinalMeters: 400)
                opts.size = geo.size
                opts.scale = UIScreen.main.scale
                let imgData = try? await MKMapSnapshotter(options: opts).start().image
                withAnimation {
                    image = imgData
                }
            }
        }
    }
}

/// Arrow pointing along the travel direction. Assumes 0° = north, clockwise.
struct HeadingArrow: View {
    let heading: Double?
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: heading == nil ? "circle.fill" : "location.north.fill")
            .font(.system(size: size))
            .foregroundStyle(.white, .orange)
            .shadow(radius: 2)
            .rotationEffect(.degrees(heading ?? 0))
    }
}

// MARK: - Generic map sheet (can replace ChargeMapSheet)

struct LocationSheet: View {
    let title: String
    let coordinate: CLLocationCoordinate2D
    var heading: Double? = nil
    var markerLabel: String = "Location"
    var markerIcon: String = "mappin"
    var tint: Color = .red
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Map(initialPosition: .region(MKCoordinateRegion(
                center: coordinate, latitudinalMeters: 400, longitudinalMeters: 400))
            ) {
                if heading != nil {
                    Annotation(markerLabel, coordinate: coordinate, anchor: .center) {
                        HeadingArrow(heading: heading, size: 32)
                    }
                } else {
                    Marker(markerLabel, systemImage: markerIcon, coordinate: coordinate)
                        .tint(tint)
                }
            }
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
                        item.name = markerLabel
                        item.openInMaps()
                    } label: {
                        Label("Open in Maps", systemImage: "map")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
