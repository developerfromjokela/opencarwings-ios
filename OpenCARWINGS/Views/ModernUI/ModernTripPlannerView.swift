//
//  ModernTripPlannerView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import SwiftUI
import MapKit
import Charts
import RestAPI
import Get

struct PlannerPlace: Equatable {
    var name: String
    var latitude: Double
    var longitude: Double
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

final class PlaceSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var query = "" { didSet { completer.queryFragment = query } }
    @Published var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = completer.results
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        results = []
    }

    func resolve(_ completion: MKLocalSearchCompletion) async -> PlannerPlace? {
        let request = MKLocalSearch.Request(completion: completion)
        guard let response = try? await MKLocalSearch(request: request).start(),
              let item = response.mapItems.first else { return nil }
        let c = item.placemark.coordinate
        return PlannerPlace(name: completion.title, latitude: c.latitude, longitude: c.longitude)
    }
}

struct ModernTripPlannerView: View {
    @Binding var token: String
    @Binding var refreshToken: String
    @Binding var serverUrl: String
    @Environment(\.openURL) private var openURL
    @Binding var car: RestAPI.Car?

    @AppStorage("planner.ocmKey") private var ocmKey = ""
    @AppStorage("planner.reserve") private var reserveSoc = 10.0
    @AppStorage("planner.maxCharge") private var maxChargeSoc = 80.0
    @AppStorage("planner.includeAC") private var includeAC = false
    @AppStorage("planner.conditions") private var conditionsRaw = Conditions.normal.rawValue

    @State private var startSoc: Double = 80
    @State private var startSocSet = false
    @State private var fromPlace: PlannerPlace? = nil
    @State private var toPlace: PlannerPlace? = nil
    @State private var searchField: SearchField? = nil

    @State private var model: ConsumptionModel? = nil
    @State private var route: MKRoute? = nil
    @State private var geometry: RouteGeometry? = nil
    @State private var routeChargers: [RouteCharger] = []
    @State private var plan: TripPlan? = nil
    @State private var plannedAt = Date()
    @State private var mapPosition: MapCameraPosition = .automatic

    @State private var planning = false
    @State private var errorText: String? = nil
    @State private var chargerNote: String? = nil
    @State private var keyDraft = ""

    @State private var sending = false
    @State private var sendMessage: String? = nil
    @State private var confirmRoutePlan = false

    private var session: SessionBindings {
        SessionBindings(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car)
    }

    enum SearchField: String, Identifiable {
        case from, to
        var id: String { rawValue }
    }

    enum Conditions: Int, CaseIterable, Identifiable {
        case warm, normal, cold, freezing
        var id: Int { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .warm: return "Warmer"
            case .normal: return "As usual"
            case .cold: return "Colder"
            case .freezing: return "Much colder"
            }
        }
        var factor: Double {
            switch self {
            case .warm: return 0.93
            case .normal: return 1.0
            case .cold: return 1.15
            case .freezing: return 1.3
            }
        }
    }

    private var conditions: Conditions { Conditions(rawValue: conditionsRaw) ?? .normal }

    // MARK: Car figures

    private var carPlace: PlannerPlace? {
        guard let lat = Double(car?.location.lat ?? ""), let lon = Double(car?.location.lon ?? ""),
              lat != 0 || lon != 0 else { return nil }
        return PlannerPlace(name: NSLocalizedString("Car's location", comment: ""), latitude: lat, longitude: lon)
    }

    private var startPlace: PlannerPlace? { fromPlace ?? carPlace }

    private var usableKWh: Double {
        let k = car?.packKWh ?? 0
        if k > 1 { return k }
        return car?.vin.starts(with: "VSK") == true ? 22 : 20
    }

    private var onboardKW: Double { car?.evInfo.isObc6kwAvail == true ? 6.6 : 3.6 }

    private var routeSpeed: Double? {
        guard let route, route.expectedTravelTime > 0 else { return nil }
        return route.distance / 1000 / (route.expectedTravelTime / 3600)
    }

    private var whPerKm: Double {
        let m = model ?? ConsumptionModel.typical(for: car)
        return m.whPerKm(atSpeed: routeSpeed) * conditions.factor
    }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                carSection
                whereSection
                optionsSection
                if ocmKey.isEmpty { keySection }
                if let errorText {
                    ModernCard {
                        Label(errorText, systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                            .foregroundStyle(ModernTheme.statusSerious)
                    }
                }
                if let plan, let route {
                    summarySection(plan)
                    mapSection(plan, route: route)
                    batterySection(plan)
                    timelineSection(plan)
                    sendSection(plan)
                    abrpSection
                    Text("Charger data © Open Charge Map contributors. Consumption is an estimate from your recent trips; hills, wind and speed change it.")
                        .font(.caption2)
                        .foregroundStyle(ModernTheme.tertiary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(ModernTheme.background.ignoresSafeArea())
        .navigationTitle(Text("Trip planner"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $searchField) { field in
            PlaceSearchSheet(title: field == .from ? "Start" : "Destination",
                             offerCar: field == .from && carPlace != nil) { place in
                if field == .from { fromPlace = place } else { toPlace = place }
                searchField = nil
                if toPlace != nil { Task { await runPlan() } }
            }
        }
        .task { await loadHistory() }
        .onAppear {
            if !startSocSet, let soc = car?.socValue, soc > 0 {
                startSoc = soc.rounded()
                startSocSet = true
            }
        }
        .onChange(of: startSoc) { _, _ in recompute() }
        .onChange(of: reserveSoc) { _, _ in recompute() }
        .onChange(of: maxChargeSoc) { _, _ in recompute() }
        .onChange(of: includeAC) { _, _ in recompute() }
        .onChange(of: conditionsRaw) { _, _ in recompute() }
        .alert(sendMessage ?? "", isPresented: Binding(get: { sendMessage != nil }, set: { if !$0 { sendMessage = nil } })) {}
        .confirmationDialog("Send route to car?", isPresented: $confirmRoutePlan, titleVisibility: .visible) {
            Button("Send route plan") { Task { await sendRoutePlan() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The car keeps up to 5 route plans. If you already have 5, the oldest one is replaced.")
        }
    }

    // MARK: Sections

    private var carSection: some View {
        let m = model ?? ConsumptionModel.typical(for: car)
        return VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Your car")
            ModernCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        ModernMetric(value: "\(Int(car?.socValue ?? 0))%", caption: "Battery now", icon: "battery.75")
                        ModernMetric(value: String(format: "%.1f kWh", usableKWh), caption: "Usable when full", icon: "bolt")
                        ModernMetric(value: car?.evInfo.soh.map { "\($0)%" } ?? "–", caption: "Battery health", icon: "heart")
                    }
                    Divider().overlay(ModernTheme.hairline)
                    HStack(spacing: 10) {
                        Image(systemName: "gauge.with.dots.needle.50percent")
                            .foregroundStyle(ModernTheme.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(format: "%.0f Wh/%@", efficiencyValue(whPerKm), distanceUnit()))
                                .font(.subheadline.weight(.medium).monospacedDigit())
                            if m.source == .history {
                                Text(String(format: NSLocalizedString("Learned from your last %d trips", comment: ""), m.tripCount))
                                    .font(.caption).foregroundStyle(ModernTheme.secondary)
                            } else {
                                Text("Typical value – not enough trips with energy data yet")
                                    .font(.caption).foregroundStyle(ModernTheme.secondary)
                            }
                        }
                        Spacer()
                        Text(String(format: NSLocalizedString("≈ %.0f %@ on a full charge", comment: ""),
                                    distanceValue(usableKWh * 1000 / max(whPerKm, 1)), distanceUnit()))
                            .font(.caption)
                            .foregroundStyle(ModernTheme.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
        }
    }

    private var whereSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Where to")
            ModernCard(padding: 0) {
                VStack(spacing: 0) {
                    placeRow(icon: "circle.circle", title: "From",
                             value: startPlace?.name ?? NSLocalizedString("Choose start", comment: ""),
                             dim: startPlace == nil) { searchField = .from }
                    Divider().overlay(ModernTheme.hairline).padding(.leading, 52)
                    placeRow(icon: "mappin.circle.fill", title: "To",
                             value: toPlace?.name ?? NSLocalizedString("Search destination", comment: ""),
                             dim: toPlace == nil) { searchField = .to }
                }
            }
            Button {
                Task { await runPlan() }
            } label: {
                HStack {
                    if planning { ProgressView().tint(.white) }
                    (planning ? Text("Planning…") : Text("Plan trip")).font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(toPlace == nil || startPlace == nil ? ModernTheme.surfaceRaised : ModernTheme.active))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(planning || toPlace == nil || startPlace == nil)
        }
    }

    private func placeRow(icon: String, title: LocalizedStringKey, value: String, dim: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(ModernTheme.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption).foregroundStyle(ModernTheme.tertiary)
                    Text(value)
                        .font(.body)
                        .foregroundStyle(dim ? ModernTheme.secondary : .white)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(ModernTheme.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Battery plan")
            ModernCard {
                VStack(alignment: .leading, spacing: 16) {
                    sliderRow(title: "Leave with", value: $startSoc, range: 5...100,
                              hint: "Defaults to the car's current charge")
                    sliderRow(title: "Always keep at least", value: $reserveSoc, range: 5...30,
                              hint: "Safety margin when arriving at a charger or the destination")
                    sliderRow(title: "Charge up to", value: $maxChargeSoc, range: 50...100,
                              hint: "Rapid charging slows down a lot above 80%")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Weather compared to your recent trips").font(.subheadline)
                        Picker("Weather", selection: $conditionsRaw) {
                            ForEach(Conditions.allCases) { c in Text(c.title).tag(c.rawValue) }
                        }
                        .pickerStyle(.segmented)
                    }
                    Toggle(isOn: $includeAC) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Allow slow AC chargers").font(.subheadline)
                            Text("Only used when no CHAdeMO rapid charger is in range")
                                .font(.caption).foregroundStyle(ModernTheme.secondary)
                        }
                    }
                    .tint(ModernTheme.active)
                    if !ocmKey.isEmpty {
                        Button("Change Open Charge Map key") {
                            keyDraft = ocmKey
                            ocmKey = ""
                        }
                        .font(.caption)
                        .foregroundStyle(ModernTheme.secondary)
                    }
                }
            }
        }
    }

    private func sliderRow(title: LocalizedStringKey, value: Binding<Double>, range: ClosedRange<Double>, hint: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text("\(Int(value.wrappedValue))%")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
            Slider(value: value, in: range, step: 1).tint(ModernTheme.active)
            Text(hint).font(.caption).foregroundStyle(ModernTheme.secondary)
        }
    }

    private var keySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Charger data")
            ModernCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("To find CHAdeMO chargers along the way, paste a free Open Charge Map API key. Without it the planner still tells you when you need to charge, but not where.")
                        .font(.subheadline)
                        .foregroundStyle(ModernTheme.secondary)
                    Link("Get a free key at openchargemap.org (sign in → My Profile → My Apps)",
                         destination: URL(string: "https://openchargemap.org/site/develop/api")!)
                        .font(.caption)
                    HStack {
                        TextField("API key", text: $keyDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.body.monospaced())
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(ModernTheme.surfaceRaised))
                        Button("Save") {
                            ocmKey = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            if toPlace != nil { Task { await runPlan() } }
                        }
                        .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
    }

    private func summarySection(_ plan: TripPlan) -> some View {
        let headline: String
        let color: Color
        if !plan.reachable {
            headline = NSLocalizedString("Can't reach the destination", comment: "")
            color = ModernTheme.statusCritical
        } else if plan.stops.isEmpty {
            headline = NSLocalizedString("No charging needed", comment: "")
            color = ModernTheme.statusGood
        } else if plan.stops.count == 1 {
            headline = NSLocalizedString("1 charging stop", comment: "")
            color = ModernTheme.statusWarning
        } else {
            headline = String(format: NSLocalizedString("%d charging stops", comment: ""), plan.stops.count)
            color = ModernTheme.statusWarning
        }
        let totalMinutes = Int((plan.driveMinutes + plan.chargeMinutes).rounded())
        return ModernCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: plan.reachable ? (plan.stops.isEmpty ? "checkmark.circle.fill" : "bolt.circle.fill") : "xmark.octagon.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline).font(.title3.weight(.semibold))
                        Text(summaryLine(plan)).font(.subheadline).foregroundStyle(ModernTheme.secondary)
                    }
                }
                HStack(alignment: .top) {
                    ModernMetric(value: String(format: "%.0f %@", distanceValue(plan.totalKm), distanceUnit()), caption: "Distance")
                    ModernMetric(value: formatMinutes(Int(plan.driveMinutes.rounded())), caption: "Driving")
                    ModernMetric(value: plan.stops.isEmpty ? "–" : formatMinutes(Int(plan.chargeMinutes.rounded())), caption: "Charging")
                    ModernMetric(value: formatMinutes(totalMinutes), caption: "Total")
                }
                if let note = chargerNote {
                    Label(note, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(ModernTheme.secondary)
                }
            }
        }
    }

    private func summaryLine(_ plan: TripPlan) -> String {
        if let arrive = plan.arrivalSoc {
            let eta = plannedAt.addingTimeInterval((plan.driveMinutes + plan.chargeMinutes) * 60)
            return String(format: NSLocalizedString("Arrive around %@ with %d%% battery", comment: ""),
                          eta.formatted(date: .omitted, time: .shortened), Int(arrive.rounded()))
        }
        if let stuck = plan.stuckAtKm {
            if routeChargers.isEmpty && ocmKey.isEmpty {
                return String(format: NSLocalizedString("You need to charge before %.0f %@. Add an Open Charge Map key to find chargers.", comment: ""),
                              distanceValue(stuck), distanceUnit())
            }
            return String(format: NSLocalizedString("No compatible charger in range after %.0f %@. Try leaving with more charge or allowing AC chargers.", comment: ""),
                          distanceValue(stuck), distanceUnit())
        }
        return ""
    }

    private func mapSection(_ plan: TripPlan, route: MKRoute) -> some View {
        let stopIDs = Set(plan.stops.map(\.site.id))
        let others = routeChargers
            .filter { !stopIDs.contains($0.id) && $0.offKm <= 5 && (includeAC || $0.charger.isDC) }
            .prefix(150)
        return VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Route")
            Map(position: $mapPosition) {
                MapPolyline(route.polyline)
                    .stroke(ModernTheme.series[0], lineWidth: 5)
                if let start = startPlace {
                    Marker(start.name, systemImage: "car.fill", coordinate: start.coordinate)
                        .tint(ModernTheme.series[0])
                }
                ForEach(Array(others)) { c in
                    Annotation(c.charger.name, coordinate: c.charger.coordinate) {
                        Circle()
                            .fill(c.charger.isDC ? ModernTheme.series[2] : ModernTheme.series[3])
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(Color.black, lineWidth: 2))
                    }
                    .annotationTitles(.hidden)
                }
                ForEach(plan.stops) { s in
                    Annotation(s.site.charger.name, coordinate: s.site.charger.coordinate) {
                        Text("\(s.number)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(ModernTheme.series[1]))
                            .overlay(Circle().stroke(Color.black, lineWidth: 2))
                    }
                }
                if let stuck = plan.stuckAtKm, let geometry, let c = geometry.coordinate(atKm: stuck) {
                    Marker("Battery at reserve", systemImage: "exclamationmark.triangle.fill", coordinate: c)
                        .tint(ModernTheme.statusCritical)
                }
                if let to = toPlace {
                    Marker(to.name, systemImage: "flag.checkered", coordinate: to.coordinate)
                        .tint(ModernTheme.series[5])
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(height: 320)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            HStack(spacing: 14) {
                legendDot(ModernTheme.series[1], "Planned stop")
                legendDot(ModernTheme.series[2], "CHAdeMO")
                if includeAC { legendDot(ModernTheme.series[3], "AC") }
            }
            .padding(.horizontal, 4)
        }
    }

    private func legendDot(_ color: Color, _ title: LocalizedStringKey) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(title).font(.caption).foregroundStyle(ModernTheme.secondary)
        }
    }

    private func batterySection(_ plan: TripPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Battery along the way")
            ModernCard {
                VStack(alignment: .leading, spacing: 8) {
                    Chart {
                        RuleMark(y: .value("Reserve", reserveSoc))
                            .foregroundStyle(ModernTheme.statusWarning.opacity(0.8))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        ForEach(plan.profile) { p in
                            LineMark(x: .value("Distance", distanceValue(p.km)),
                                     y: .value("Battery", p.soc))
                                .foregroundStyle(ModernTheme.series[0])
                                .lineStyle(StrokeStyle(lineWidth: 2))
                        }
                        ForEach(plan.stops) { s in
                            PointMark(x: .value("Distance", distanceValue(s.site.alongKm)),
                                      y: .value("Battery", s.arriveSoc))
                                .foregroundStyle(ModernTheme.series[1])
                                .symbolSize(70)
                                .annotation(position: .bottom, spacing: 4) {
                                    Text("\(s.number)")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(ModernTheme.secondary)
                                }
                        }
                        if let stuck = plan.stuckAtKm {
                            PointMark(x: .value("Distance", distanceValue(stuck)),
                                      y: .value("Battery", reserveSoc))
                                .foregroundStyle(ModernTheme.statusCritical)
                                .symbol(.cross)
                                .symbolSize(90)
                        }
                    }
                    .chartYScale(domain: 0...100)
                    .chartYAxis {
                        AxisMarks(values: [0.0, 25.0, 50.0, 75.0, 100.0]) { v in
                            AxisGridLine().foregroundStyle(ModernTheme.hairline)
                            AxisValueLabel { Text("\(Int(v.as(Double.self) ?? 0))%") }
                        }
                    }
                    .chartXAxisLabel(distanceUnit())
                    .frame(height: 200)
                    HStack(spacing: 14) {
                        legendDot(ModernTheme.series[0], "Battery")
                        legendDot(ModernTheme.series[1], "Charging stop")
                        HStack(spacing: 6) {
                            Rectangle().fill(ModernTheme.statusWarning).frame(width: 12, height: 1.5)
                            Text("Your reserve").font(.caption).foregroundStyle(ModernTheme.secondary)
                        }
                    }
                }
            }
        }
    }

    private func timelineSection(_ plan: TripPlan) -> some View {
        let socPerKm = whPerKm / 1000 / usableKWh * 100
        var clock = plannedAt
        var rows: [AnyView] = []

        rows.append(AnyView(TimelinePoint(icon: "car.fill", color: ModernTheme.series[0],
                                          title: startPlace?.name ?? "",
                                          detail: String(format: NSLocalizedString("Leave %@ with %d%%", comment: ""),
                                                         clock.formatted(date: .omitted, time: .shortened), Int(startSoc)))))
        for s in plan.stops {
            rows.append(AnyView(TimelineLeg(km: s.legKm, minutes: s.driveMinutes, usesSoc: s.legKm * socPerKm)))
            clock = clock.addingTimeInterval(s.driveMinutes * 60)
            let arrive = clock
            clock = clock.addingTimeInterval(s.minutes * 60)
            rows.append(AnyView(StopCard(stop: s, arrive: arrive, leave: clock) {
                Task { await sendLocations([(s.site.charger.name, s.site.charger.coordinate)]) }
            }))
        }
        if let arrive = plan.arrivalSoc {
            rows.append(AnyView(TimelineLeg(km: plan.finalLegKm, minutes: plan.finalLegMinutes, usesSoc: plan.finalLegKm * socPerKm)))
            clock = clock.addingTimeInterval(plan.finalLegMinutes * 60)
            rows.append(AnyView(TimelinePoint(icon: "flag.checkered", color: ModernTheme.series[5],
                                              title: toPlace?.name ?? "",
                                              detail: String(format: NSLocalizedString("Arrive around %@ with %d%%", comment: ""),
                                                             clock.formatted(date: .omitted, time: .shortened), Int(arrive.rounded())))))
        } else if let stuck = plan.stuckAtKm {
            rows.append(AnyView(TimelinePoint(icon: "exclamationmark.triangle.fill", color: ModernTheme.statusCritical,
                                              title: NSLocalizedString("Battery reaches your reserve", comment: ""),
                                              detail: String(format: NSLocalizedString("After about %.0f %@ – a charge is needed before this point", comment: ""),
                                                             distanceValue(stuck), distanceUnit()))))
        }

        return VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Step by step")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in rows[i] }
            }
        }
    }

    private func sendSection(_ plan: TripPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Send to car")
            ModernCard {
                VStack(alignment: .leading, spacing: 12) {
                    (plan.stops.isEmpty
                     ? Text("Send the destination to the car's navigation through OpenCARWINGS.")
                     : Text("Send the trip to the car's navigation through OpenCARWINGS, with the charging stops as waypoints."))
                        .font(.subheadline)
                        .foregroundStyle(ModernTheme.secondary)
                    if !plan.stops.isEmpty {
                        sendButton(icon: "point.topleft.down.to.point.bottomright.curvepath", title: "Send route plan with stops") {
                            confirmRoutePlan = true
                        }
                    }
                    sendButton(icon: "mappin.and.ellipse",
                               title: plan.stops.isEmpty ? "Send destination" : "Send stops and destination as locations") {
                        var list: [(String, CLLocationCoordinate2D)] = plan.stops.map {
                            (String(format: NSLocalizedString("Charge %d %@", comment: ""), $0.number, $0.site.charger.name), $0.site.charger.coordinate)
                        }
                        if let to = toPlace { list.append((to.name, to.coordinate)) }
                        Task { await sendLocations(list) }
                    }
                    Text("The navigation unit must be connected to OpenCARWINGS (see the Navi setup guide). The car downloads them the next time it connects.")
                        .font(.caption)
                        .foregroundStyle(ModernTheme.tertiary)
                }
            }
        }
    }

    // Abrp deep links are free as long as the link text names abrp; there is no charge level parameter
    private var abrpSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "A Better Routeplanner")
            ModernCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Compare the trip in ABRP. It plans with the car saved in your ABRP account.")
                        .font(.subheadline)
                        .foregroundStyle(ModernTheme.secondary)
                    if let url = abrpTripURL {
                        linkButton(icon: "arrow.up.right.square", title: "Open the trip in ABRP") { openURL(url) }
                    }
                    if let url = portalCarURL {
                        linkButton(icon: "link", title: "Connect the car to ABRP") { openURL(url) }
                    }
                    Text("Connecting sends the battery level and position to ABRP, so its plans start from the real charge, and a LEAF ZE1 with the navigation online can show ABRP's charging stops on the car's screen. Copy your car's live data token in ABRP, then paste it as ABRP Token on the car's page in OpenCARWINGS.")
                        .font(.caption)
                        .foregroundStyle(ModernTheme.tertiary)
                }
            }
        }
    }

    private var abrpTripURL: URL? {
        guard let start = startPlace, let dest = toPlace else { return nil }
        let places: [[String: Any]] = [start, dest].map { ["address": $0.name, "lat": $0.latitude, "lon": $0.longitude] }
        guard let data = try? JSONSerialization.data(withJSONObject: places),
              let json = String(data: data, encoding: .utf8) else { return nil }
        var components = URLComponents(string: "https://abetterrouteplanner.com/")
        components?.queryItems = [URLQueryItem(name: "destinations", value: json)]
        return components?.url
    }

    // The abrp token can only be set in the web portal, not through the api
    private var portalCarURL: URL? {
        guard let vin = car?.vin, !vin.isEmpty else { return nil }
        let base = serverUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: "\(base)/car/\(vin)/")
    }

    private func linkButton(icon: String, title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon)
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(ModernTheme.surfaceRaised))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    private func sendButton(icon: String, title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                if sending { ProgressView().tint(.white) } else { Image(systemName: icon) }
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(ModernTheme.surfaceRaised))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(sending)
    }

    // MARK: Work

    private func loadHistory() async {
        guard model == nil, let vin = car?.vin else { return }
        let since = Calendar.current.date(byAdding: .day, value: -120, to: Date())
        if let result = try? await ProbeLoader.trips(session, vin: vin, since: since, maxPages: 4) {
            model = ConsumptionModel.learn(from: result.trips, car: car)
            recompute()
        }
    }

    private func runPlan() async {
        guard let start = startPlace, let dest = toPlace else { return }
        planning = true
        errorText = nil
        chargerNote = nil
        defer { planning = false }

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: dest.coordinate))
        request.transportType = .automobile
        let found: MKRoute
        do {
            guard let r = try await MKDirections(request: request).calculate().routes.first else {
                errorText = NSLocalizedString("No driving route found.", comment: "")
                return
            }
            found = r
        } catch {
            errorText = NSLocalizedString("Could not get a driving route. Check your connection and try again.", comment: "")
            return
        }

        let geo = RouteGeometry(polyline: found.polyline)
        var nearby: [RouteCharger] = []
        if !ocmKey.isEmpty {
            do {
                let list = try await ChargerService.chargers(along: geo.coords, cumKm: geo.cumKm, key: ocmKey,
                                                             includeAC: true, acTypes: ChargerService.acTypes(for: car))
                nearby = list.compactMap { c in
                    let p = geo.project(c.coordinate)
                    return p.offKm <= 15 ? RouteCharger(charger: c, alongKm: p.alongKm, offKm: p.offKm) : nil
                }
                .sorted { $0.alongKm < $1.alongKm }
                if nearby.isEmpty { chargerNote = NSLocalizedString("No compatible chargers found near this route.", comment: "") }
            } catch {
                chargerNote = error.localizedDescription
            }
        }

        route = found
        geometry = geo
        routeChargers = nearby
        plannedAt = Date()
        mapPosition = .automatic
        recompute()
    }

    private func recompute() {
        guard let geometry, let route else { return }
        let settings = PlanSettings(
            usableKWh: usableKWh,
            startSoc: startSoc,
            reserveSoc: reserveSoc,
            maxChargeSoc: max(maxChargeSoc, reserveSoc + 10),
            whPerKm: whPerKm,
            onboardKW: onboardKW,
            includeAC: includeAC)
        plan = TripPlanner.plan(geometry: geometry, driveSeconds: route.expectedTravelTime,
                                chargers: routeChargers, settings: settings)
    }

    // MARK: Send to car

    private static func coord(_ v: Double) -> String { String(format: "%.7f", v) }

    private func sendRoutePlan() async {
        guard let vin = car?.vin, let plan, let start = startPlace, let dest = toPlace else { return }
        var rp = RoutePlan(
            name: String(dest.name.prefix(31)),
            startName: String(start.name.prefix(30)),
            startLat: Self.coord(start.latitude), startLon: Self.coord(start.longitude),
            finishName: String(dest.name.prefix(30)),
            finishLat: Self.coord(dest.latitude), finishLon: Self.coord(dest.longitude))
        for (i, s) in plan.stops.prefix(5).enumerated() {
            let name = String(s.site.charger.name.prefix(30))
            let lat = Self.coord(s.site.charger.latitude), lon = Self.coord(s.site.charger.longitude)
            switch i {
            case 0: rp.point1Name = name; rp.point1Lat = lat; rp.point1Lon = lon
            case 1: rp.point2Name = name; rp.point2Lat = lat; rp.point2Lon = lon
            case 2: rp.point3Name = name; rp.point3Lat = lat; rp.point3Lon = lon
            case 3: rp.point4Name = name; rp.point4Lat = lat; rp.point4Lon = lon
            default: rp.point5Name = name; rp.point5Lat = lat; rp.point5Lon = lon
            }
        }

        // Server replaces the whole list (max 5)
        let existing = (car?.routePlans ?? [])
            .sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
            .suffix(4)
            .map { p -> RoutePlan in
                var copy = p
                copy.id = nil
                copy.createdAt = nil
                return copy
            }
        var body = CarUpdating()
        body.routePlans = existing + [rp]
        let request = body

        sending = true
        defer { sending = false }
        do {
            let updated = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).patch(request)).value
            }
            car = updated
            Haptics.success()
            sendMessage = plan.stops.count > 5
                ? NSLocalizedString("Route sent. Only the first 5 charging stops fit in a route plan.", comment: "")
                : NSLocalizedString("Route plan sent to the car.", comment: "")
        } catch {
            sendMessage = NSLocalizedString("Could not send the route. Please try again later.", comment: "")
        }
    }

    private func sendLocations(_ places: [(String, CLLocationCoordinate2D)]) async {
        guard let vin = car?.vin, !places.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            var latest: RestAPI.Car? = nil
            for (name, c) in places.suffix(6) {
                var body = CarUpdating()
                body.sendToCarLocation = SendToCarLocation(
                    lat: Self.coord(c.latitude), lon: Self.coord(c.longitude), name: String(name.prefix(32)))
                let request = body
                latest = try await session.authorized { client in
                    try await client.send(Paths.api.car.vin(vin).patch(request)).value
                }
            }
            if let latest { car = latest }
            Haptics.success()
            sendMessage = places.count == 1
                ? String(format: NSLocalizedString("%@ sent to the car.", comment: ""), places[0].0)
                : String(format: NSLocalizedString("%d locations sent to the car.", comment: ""), min(places.count, 6))
        } catch {
            sendMessage = NSLocalizedString("Could not send to the car. Please try again later.", comment: "")
        }
    }
}

// MARK: - Timeline pieces

private struct TimelinePoint: View {
    var icon: String
    var color: Color
    var title: String
    var detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(color))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).lineLimit(2)
                Text(detail).font(.subheadline).foregroundStyle(ModernTheme.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }
}

private struct TimelineLeg: View {
    var km: Double
    var minutes: Double
    var usesSoc: Double

    var body: some View {
        HStack(spacing: 14) {
            Rectangle()
                .fill(ModernTheme.tertiary)
                .frame(width: 2, height: 34)
                .frame(width: 30)
            Text(String(format: NSLocalizedString("Drive %.0f %@ · %@ · uses about %d%%", comment: ""),
                        distanceValue(km), distanceUnit(), formatMinutes(Int(minutes.rounded())), Int(usesSoc.rounded())))
                .font(.caption)
                .foregroundStyle(ModernTheme.tertiary)
            Spacer()
        }
    }
}

private struct StopCard: View {
    var stop: PlanStop
    var arrive: Date
    var leave: Date
    var onSend: () -> Void

    var body: some View {
        let c = stop.site.charger
        HStack(alignment: .top, spacing: 14) {
            Text("\(stop.number)")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(ModernTheme.series[1]))
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).font(.body.weight(.semibold)).lineLimit(2)
                    let sub = [c.operatorName, c.address].compactMap { $0 }.joined(separator: " · ")
                    if !sub.isEmpty {
                        Text(sub).font(.caption).foregroundStyle(ModernTheme.secondary).lineLimit(2)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(Int(stop.arriveSoc.rounded()))%")
                        .foregroundStyle(ModernTheme.statusWarning)
                    Image(systemName: "arrow.right").font(.caption).foregroundStyle(ModernTheme.tertiary)
                    Text("\(Int(stop.departSoc.rounded()))%")
                        .foregroundStyle(ModernTheme.statusGood)
                    Spacer()
                    Text(formatMinutes(max(1, Int(stop.minutes.rounded()))))
                }
                .font(.system(size: 22, weight: .medium, design: .rounded).monospacedDigit())

                VStack(alignment: .leading, spacing: 4) {
                    Label(String(format: NSLocalizedString("Arrive %@ · charge %.1f kWh · leave %@", comment: ""),
                                 arrive.formatted(date: .omitted, time: .shortened), stop.addedKWh,
                                 leave.formatted(date: .omitted, time: .shortened)),
                          systemImage: "clock")
                    Label(connectorText, systemImage: stop.usesDC ? "bolt.fill" : "powerplug")
                    if stop.site.offKm > 0.5 {
                        Label(String(format: NSLocalizedString("%.1f %@ off the route", comment: ""),
                                     distanceValue(stop.site.offKm), distanceUnit()),
                              systemImage: "arrow.turn.up.right")
                    }
                    if let cost = c.cost, !cost.isEmpty {
                        Label(cost, systemImage: "creditcard").lineLimit(2)
                    }
                }
                .font(.caption)
                .foregroundStyle(ModernTheme.secondary)

                HStack(spacing: 10) {
                    Button {
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: c.coordinate))
                        item.name = c.name
                        _ = item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
                    } label: {
                        Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                    }
                    Button(action: onSend) {
                        Label("Send to car", systemImage: "car")
                    }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .tint(.white)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ModernTheme.surface))
        }
        .padding(.vertical, 6)
    }

    private var connectorText: String {
        let c = stop.site.charger
        if stop.usesDC {
            return String(format: NSLocalizedString("CHAdeMO %.0f kW · %d plug(s)", comment: ""), c.dcKW ?? 50, c.dcCount)
        }
        return String(format: NSLocalizedString("AC %.0f kW (car takes %.1f kW) · %d plug(s)", comment: ""),
                      c.acKW ?? 7, min(stop.powerKW, 6.6), c.acCount)
    }
}

// MARK: - Search sheet

private struct PlaceSearchSheet: View {
    var title: LocalizedStringKey
    var offerCar: Bool
    var onPick: (PlannerPlace?) -> Void

    @StateObject private var search = PlaceSearch()
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List {
                if offerCar {
                    Button {
                        onPick(nil)
                    } label: {
                        Label("Car's location", systemImage: "car.fill")
                    }
                }
                ForEach(search.results, id: \.self) { r in
                    Button {
                        Task {
                            if let place = await search.resolve(r) { onPick(place) }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.title).foregroundStyle(.primary)
                            if !r.subtitle.isEmpty {
                                Text(r.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: Text("Address or place"))
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
