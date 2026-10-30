//
//  LocationHistoryView.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 30.10.2026.
//

import SwiftUI
import MapKit
import RestAPI

private struct TrackPoint: Identifiable {
    let id: Int
    let coordinate: CLLocationCoordinate2D
    let date: Date?
}

struct LocationHistoryView: View {
    @StateObject private var viewModel: LocationProbeViewModel

    @State private var isExpanded = false
    @State private var cameraRequest: CameraRequest? = nil
    @State private var tabBarTop: CGFloat?
    @State private var selectedPointID: Int?

    // Tweak these
    private let collapsedFraction: CGFloat = 0.32
    private let expandedFraction: CGFloat = 0.60
    private let extraBreathingRoom: CGFloat = 0
    private let overshootAllowance: CGFloat = 130

    init(token: Binding<String>, refreshToken: Binding<String>,
         serverUrl: Binding<String>, car: Binding<Car?>) {
        _viewModel = StateObject(wrappedValue: LocationProbeViewModel(
            session: SessionBindings(
                token: token,
                refreshToken: refreshToken,
                serverUrl: serverUrl,
                car: car
            )))
    }

    private var points: [TrackPoint] {
        viewModel.records.enumerated().compactMap { index, record in
            guard let lat = Double(record.latitude ?? ""),
                  let lon = Double(record.longitude ?? ""),
                  !(lat == 0 && lon == 0) else { return nil }
            return TrackPoint(id: index,
                              coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                              date: record.timestamp)
        }
    }
    
    private var coordinates: [CLLocationCoordinate2D] { points.map(\.coordinate) }

    var body: some View {
        GeometryReader { outer in
            let bottomInset = outer.safeAreaInsets.bottom
            let fullHeight = outer.size.height + bottomInset
            let screenBottom = outer.frame(in: .global).maxY + bottomInset

            let tabBarSpace: CGFloat = tabBarTop.map { max(0, screenBottom - $0) } ?? 0
            let clearance = max(bottomInset, tabBarSpace) + extraBreathingRoom

            let expandedHeight = fullHeight * expandedFraction
            let collapsedHeight = fullHeight * collapsedFraction
            let coveredHeight = isExpanded ? expandedHeight : collapsedHeight

            ZStack(alignment: .bottom) {
                TrackMapView(points: points, cameraRequest: cameraRequest)
                    .ignoresSafeArea(edges: .top)

                BottomPanel(
                    isExpanded: $isExpanded,
                    expandedHeight: expandedHeight,
                    collapsedHeight: collapsedHeight,
                    overshoot: overshootAllowance
                ) {
                    panelContent(clearance: clearance + overshootAllowance, isLoading: viewModel.isLoading)
                }
            }
            .frame(width: outer.size.width, height: fullHeight, alignment: .bottom)
            .frame(width: outer.size.width, height: outer.size.height, alignment: .top)
            .onAppear {
                Task {
                    await viewModel.fetchProbeData()
                }
                fitCamera(viewHeight: fullHeight, coveredHeight: coveredHeight,
                          topInset: outer.safeAreaInsets.top, animated: false)
            }
            .onChange(of: isExpanded) { _, _ in
                fitCamera(viewHeight: fullHeight, coveredHeight: coveredHeight,
                          topInset: outer.safeAreaInsets.top, animated: true)
            }
            .onChange(of: viewModel.records.count) { _, _ in
                fitCamera(viewHeight: fullHeight, coveredHeight: coveredHeight,
                          topInset: outer.safeAreaInsets.top, animated: true)
            }
            .onChange(of: tabBarTop) { _, _ in
                fitCamera(viewHeight: fullHeight, coveredHeight: coveredHeight,
                          topInset: outer.safeAreaInsets.top, animated: false)
            }
        }
        .background(TabBarTopReader(top: $tabBarTop))
    }

    // MARK: - Panel content

    private func panelContent(clearance: CGFloat, isLoading: Bool) -> some View {
        ZStack {
            VStack(spacing: 0) {
                Capsule()
                    .fill(.primary.opacity(0.3))
                    .frame(width: 36, height: 5)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())

                CalendarPickerView(
                    selectedDate: $viewModel.currentDate,
                    selectedFilter: $viewModel.selectedFilter,
                    onDateChanged: {
                        Task { await viewModel.fetchProbeData() }
                    }
                )
                .padding(.bottom, clearance)
            }
            if isLoading {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(.ultraThinMaterial.opacity(0.8))
                    
                    ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(1.2)
                        .tint(.blue)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isLoading)
    }

    private func fitCamera(viewHeight: CGFloat,
                           coveredHeight: CGFloat,
                           topInset: CGFloat,
                           animated: Bool) {
        let coords = coordinates
        guard !coords.isEmpty else { return }

        let insets = UIEdgeInsets(
            top: topInset,        // navigation bar + gap
            left: 32,
            bottom: coveredHeight, // panel + gap
            right: 32
        )
        cameraRequest = CameraRequest(coordinates: coords, insets: insets, animated: animated)
    }
}

// MARK: - Draggable bottom panel

private struct BottomPanel<Content: View>: View {
    @Binding var isExpanded: Bool
    let expandedHeight: CGFloat
    let collapsedHeight: CGFloat
    let overshoot: CGFloat
    @ViewBuilder let content: () -> Content

    @State private var dragOffset: CGFloat = 0

    private var hiddenWhenCollapsed: CGFloat { expandedHeight - collapsedHeight }
    private var restingOffset: CGFloat { isExpanded ? 0 : hiddenWhenCollapsed }

    var body: some View {
        content()
            // Taller than needed: the extra sits below the screen edge and only
            // becomes visible when the spring overshoots upward.
            .frame(height: expandedHeight + overshoot, alignment: .top)
            .frame(maxWidth: .infinity)
            .panelBackground(
                UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32)
            )
            .offset(y: restingOffset + resisted(dragOffset) + overshoot)
            .gesture(drag)
    }

    private var drag: some Gesture {
        DragGesture()
            .onChanged { value in
                dragOffset = value.translation.height
            }
            .onEnded { value in
                let projected = restingOffset + value.predictedEndTranslation.height
                let shouldExpand = projected < hiddenWhenCollapsed / 2

                withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) {
                    isExpanded = shouldExpand
                    dragOffset = 0
                }
            }
    }

    /// Rubber-band resistance when dragging past either end.
    private func resisted(_ translation: CGFloat) -> CGFloat {
        let position = restingOffset + translation
        let limit = hiddenWhenCollapsed

        func band(_ x: CGFloat) -> CGFloat { 40 * (1 - exp(-x / 40)) }

        let clamped: CGFloat
        if position < 0 {
            clamped = -band(-position)
        } else if position > limit {
            clamped = limit + band(position - limit)
        } else {
            clamped = position
        }
        return clamped - restingOffset
    }
}

private struct TabBarTopReader: UIViewRepresentable {
    @Binding var top: CGFloat?

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.isUserInteractionEnabled = false
        view.onMeasure = { value in
            if top != value { top = value }
        }
        return view
    }

    func updateUIView(_ uiView: ReaderView, context: Context) {
        uiView.measure()
    }

    final class ReaderView: UIView {
        var onMeasure: ((CGFloat?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            measure()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            measure()
        }

        func measure() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                guard let tabBar = Self.findTabBar(in: window), !tabBar.isHidden else {
                    self.onMeasure?(nil)
                    return
                }
                let frame = tabBar.convert(tabBar.bounds, to: nil)
                self.onMeasure?(frame.minY)
            }
        }

        private static func findTabBar(in view: UIView) -> UITabBar? {
            if let tabBar = view as? UITabBar { return tabBar }
            for sub in view.subviews {
                if let found = findTabBar(in: sub) { return found }
            }
            return nil
        }
    }
}

private extension View {
    @ViewBuilder
    func panelBackground<S: Shape>(_ shape: S) -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .shadow(color: .black.opacity(0.15), radius: 8, y: -2)
        }
    }
}

private final class TrackAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let title: String?

    init(point: TrackPoint) {
        coordinate = point.coordinate
        title = DateUtils.formatToLocalDate(point.date, .medium, .short) ?? "No timestamp"
    }
}

private struct CameraRequest {
    let id = UUID()
    let coordinates: [CLLocationCoordinate2D]
    let insets: UIEdgeInsets
    let animated: Bool
}

private enum Dot {
    static func image(color: UIColor, size: CGFloat) -> UIImage {
        let padding: CGFloat = 8
        let total = size + padding * 2
        return UIGraphicsImageRenderer(size: CGSize(width: total, height: total)).image { ctx in
            let outer = CGRect(x: padding, y: padding, width: size, height: size)
            UIColor.white.setFill()
            ctx.cgContext.fillEllipse(in: outer)
            color.setFill()
            ctx.cgContext.fillEllipse(in: outer.insetBy(dx: 2, dy: 2))
        }
    }
}

private struct TrackMapView: UIViewRepresentable {
    let points: [TrackPoint]
    let cameraRequest: CameraRequest?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.pointOfInterestFilter = .excludingAll   // optional: cleaner map
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator

        var hasher = Hasher()
        for p in points {
            hasher.combine(p.coordinate.latitude)
            hasher.combine(p.coordinate.longitude)
            hasher.combine(p.date)
        }
        let signature = hasher.finalize()

        if signature != c.signature {
            c.signature = signature
            map.removeOverlays(map.overlays)
            map.removeAnnotations(map.annotations)

            let coords = points.map(\.coordinate)
            if coords.count > 1 {
                map.addOverlay(MKPolyline(coordinates: coords, count: coords.count))
            }
            map.addAnnotations(points.map { TrackAnnotation(point: $0) })
        }

        if let request = cameraRequest, request.id != c.lastRequestID {
            c.lastRequestID = request.id

            var rect = MKMapRect.null
            for coord in request.coordinates {
                let p = MKMapPoint(coord)
                rect = rect.union(MKMapRect(x: p.x, y: p.y, width: 0, height: 0))
            }

            // Avoid over-zooming when there is a single point or all points are very close
            let minSize = MKMapPointsPerMeterAtLatitude(request.coordinates[0].latitude) * 500
            if rect.width < minSize || rect.height < minSize {
                let dx = max(0, (minSize - rect.width) / 2)
                let dy = max(0, (minSize - rect.height) / 2)
                rect = rect.insetBy(dx: -dx, dy: -dy)
            }

            map.setVisibleMapRect(rect, edgePadding: request.insets, animated: request.animated)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var signature: Int?
        var lastRequestID: UUID?

        private let normalImage = Dot.image(color: .systemOrange, size: 10)
        private let selectedImage = Dot.image(color: .systemBlue, size: 16)

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard annotation is TrackAnnotation else { return nil }
            let id = "trackDot"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: id)
                ?? MKAnnotationView(annotation: annotation, reuseIdentifier: id)
            view.annotation = annotation
            view.image = normalImage
            view.canShowCallout = true
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            view.image = selectedImage
        }

        func mapView(_ mapView: MKMapView, didDeselect view: MKAnnotationView) {
            view.image = normalImage
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let polyline = overlay as? MKPolyline else {
                return MKOverlayRenderer(overlay: overlay)
            }
            let renderer = MKPolylineRenderer(polyline: polyline)
            renderer.strokeColor = .systemOrange
            renderer.lineWidth = 3
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }
    }
}
