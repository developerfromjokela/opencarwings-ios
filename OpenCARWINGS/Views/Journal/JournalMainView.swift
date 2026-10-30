//
//  EVInfoView.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 30.4.2025.
//

import SwiftUI
import RestAPI


// MARK: - Root screen

struct JournalMainView: View {
    @Binding var token: String
    @Binding var refreshToken: String
    @Binding var serverUrl: String
    @Binding var car: Car?

    private enum Tab: String, CaseIterable, Identifiable {
        case trips = "trips"
        case charging = "charging"
        case locationHistory = "locationHistory"
        case absHistory = "absHistory"
        case excessiveAC = "excessiveAC"
        case excessiveIdling = "excessiveIdling"
        case dtcHistory = "dtcHistory"
        case pluginEvents = "pluginEvents"
        
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .trips: return "car.side"
            case .charging: return "bolt.fill"
            case .locationHistory: return "map.fill"
            case .absHistory: return "abs.brakesignal"
            case .dtcHistory: return "exclamationmark.warninglight.fill"
            case .excessiveAC: return "fan.fill"
            case .excessiveIdling: return "clock.badge.xmark"
            case .pluginEvents: return "ev.plug.ac.type.2"
            }
        }
    }

    @State private var selectedTab: Tab = .trips


    var body: some View {
        TabView(selection: $selectedTab) {
            TripsJournalView(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car).tabItem {
                Label(LocalizedStringKey("Trips"), systemImage: Tab.trips.icon)
            }
            .tag(Tab.trips)
            ChargingJournalView(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car).tabItem {
                Label(LocalizedStringKey("Charging.Journal"), systemImage: Tab.charging.icon)
            }
            .tag(Tab.charging)
            LocationHistoryView(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car).tabItem {
                Label(LocalizedStringKey("Location History"), systemImage: Tab.locationHistory.icon)
            }
            .tag(Tab.locationHistory)
            ABSEventJournalView(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car).tabItem {
                Label(LocalizedStringKey("ABS Events"), systemImage: Tab.absHistory.icon)
            }
            .tag(Tab.absHistory)
            ExcessiveACJournalView(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car).tabItem {
                Label(LocalizedStringKey("Excessive A/C"), systemImage: Tab.excessiveAC.icon)
            }
            .tag(Tab.excessiveAC)
            ExcessiveIdlingJournalView(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car).tabItem {
                Label(LocalizedStringKey("Excessive Idling"), systemImage: Tab.excessiveIdling.icon)
            }
            .tag(Tab.excessiveIdling)
            ChargePlugJournalView(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car).tabItem {
                Label(LocalizedStringKey("Charging Plug"), systemImage: Tab.pluginEvents.icon)
            }
            .tag(Tab.pluginEvents)
        }.navigationTitle(Text("Journeys & Charging"))
    }
}
