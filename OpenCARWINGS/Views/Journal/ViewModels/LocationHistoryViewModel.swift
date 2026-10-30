//
//  LocationHistoryViewModel.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 30.10.2026.
//

import SwiftUI
import MapKit
import RestAPI
import Get

@MainActor
public final class LocationProbeViewModel: ObservableObject {
    @Published var records: [RestAPI.CRMDistanceRecord] = []
    @Published var isLoading = false
    @Published var error: String? = nil
    @Published var selectedFilter: ProbeFilter = .singleDay
    @Published var currentDate = Date()
    @Published var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 60.1699, longitude: 24.9384),
        span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
    )

    let session: SessionBindings

    init(session: SessionBindings) {
        self.session = session
    }
    
    public enum ProbeFilter: String, CaseIterable, Identifiable {
            case singleDay = "Single Day"
            case singleWeek = "Single Week"
            case singleMonth = "Single Month"
            public var id: String { rawValue }
        }

    func fetchProbeData() async {
        guard !isLoading else { return }
        isLoading = true
        error = nil

        let formatter = ISO8601DateFormatter()
        let (start, end) = getDateRange()
        let startString = formatter.string(from: start)
        let endString = formatter.string(from: end)

        do {
            let response = try await session.authorized { client in
                print(startString, endString)
                let request = Paths.api.probe.location.vin(session.car.wrappedValue?.vin ?? "").get(start: startString, end: endString)
                return try await client.send(request)
            }
            
            self.records = response.value

            if let first = records.first, let lat = Double(first.latitude ?? "0.0"), let lon = Double(first.longitude ?? "0.0"), !(lat == 0 && lon == 0) {
                withAnimation {
                    region.center = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                }
            }
        } catch let e {
            self.error = e.localizedDescription
            print("Failed to fetch probe location data: \(e)")
        }
        isLoading = false
    }

    func shiftDate(by value: Int) {
        let calendar = Calendar.current
        let component: Calendar.Component = switch selectedFilter {
        case .singleDay: .day
        case .singleWeek: .weekOfYear
        case .singleMonth: .month
        }
        if let newDate = calendar.date(byAdding: component, value: value, to: currentDate) {
            currentDate = newDate
            Task { await fetchProbeData() }
        }
    }

    private func getDateRange() -> (Date, Date) {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: currentDate)
        let end: Date
        
        switch selectedFilter {
        case .singleDay:
            end = calendar.date(byAdding: .day, value: 1, to: start)!
        case .singleWeek:
            end = calendar.date(byAdding: .weekOfYear, value: 1, to: start)!
        case .singleMonth:
            end = calendar.date(byAdding: .month, value: 1, to: start)!
        }
        return (start, end)
    }
}
