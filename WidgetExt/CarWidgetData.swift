//
//  CarWidgetData.swift
//  WidgetExt
//
//  Created by Tenaya Masai on 28.11.2026.
//

import Foundation
import SwiftUI
import WidgetKit
import AppIntents
import RestAPI
import Get
import KeychainAccess

// MARK: - API

enum WidgetAPI {
    private static var server: String {
        let s = (try? KeychainConfig.keychain().get("ocw_server")) ?? ""
        return s.isEmpty ? "https://opencarwings.viaaq.eu" : s
    }

    // runs a request, and once more with a renewed token when the old one has run out
    static func authorized<T>(_ request: (APIClient) async throws -> T) async throws -> T {
        let keychain = KeychainConfig.keychain()
        let token = (try? keychain.get("ocw_access_token")) ?? ""
        let refresh = (try? keychain.get("ocw_refresh_token")) ?? ""
        let client = OCWAPIClientFactory.createAPIClient(server, token)
        do {
            return try await request(client)
        } catch let e as OCWAPIError {
            switch await SessionHandler.checkAndRenewSession(client, e, refresh, token) {
            case let .ok(newToken):
                try? keychain.set(newToken?.access ?? "", key: "ocw_access_token")
                try? keychain.set(newToken?.refresh ?? "", key: "ocw_refresh_token")
                return try await request(OCWAPIClientFactory.createAPIClient(server, newToken?.access ?? ""))
            case let .error(error):
                throw error
            case .invalidRefreshToken:
                try? keychain.set("", key: "ocw_refresh_token")
                throw e
            }
        }
    }

    static func car(vin: String) async throws -> Car {
        try await authorized { client in
            try await client.send(Paths.api.car.vin(vin).get).value
        }
    }

    static func trips(vin: String, count: Int) async throws -> [CRMTrip] {
        try await authorized { client in
            try await client.send(Paths.api.car.vin(vin).probe.trips.get(page: nil, pageSize: count)).value.results
        }.sorted { $0.startTs > $1.startTs }
    }

    // refresh 1, start charging 2, climate on 3, climate off 4; nothing that unlocks or honks
    static func send(vin: String, command: Int) async {
        guard [1, 2, 3, 4].contains(command) else { return }
        let body = Paths.api.command.vin(vin).post(.init(commandType: Double(command), commandPayload: nil, commandPin: nil))
        _ = try? await authorized { client in
            try await client.send(body)
        }
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, *) { ControlCenter.shared.reloadAllControls() }
    }

    static func selectedCar(_ car: CarEntity?) async -> CarEntity? {
        if let car { return car }
        return await CarQuery().defaultResult()
    }
}

// MARK: - What the widgets show

struct CarSnapshot {
    var vin: String
    var name: String
    var image: String
    var soc: Double
    var rangeKm: Int?
    var rangeAcOnKm: Int?
    var charging: Bool
    var quick: Bool
    var pluggedIn: Bool
    var climateOn: Bool
    var cabinTemp: Double?
    var minutesLeft: Int?
    var updated: Date?

    init(_ car: Car) {
        vin = car.vin
        name = car.nickname ?? car.vin
        image = car.color?.rawValue.starts(with: "l2_") == true || car.tcuVer == "TCU033" ? "LeafZE1" : "Leaf"
        soc = (car.evInfo.socDisplay ?? car.evInfo.soc) ?? 0
        rangeKm = car.evInfo.rangeAcoff
        rangeAcOnKm = car.evInfo.rangeAcon
        charging = car.evInfo.isCharging == true || car.evInfo.isQuickCharging == true
        quick = car.evInfo.isQuickCharging == true
        pluggedIn = car.evInfo.isPluggedIn == true
        climateOn = car.evInfo.isAcStatus == true
        cabinTemp = car.tcuVer == "TCU033" ? car.evInfo.cabinTemp : nil
        updated = car.evInfo.lastUpdated ?? car.lastConnection
        let invalid: Set<Int> = [2047, 4097]
        var minutes: Int? = nil
        if let v = car.evInfo.limitChgTime, !invalid.contains(v) { minutes = v }
        if let v = car.evInfo.fullChgTime, !invalid.contains(v) { minutes = v }
        if car.evInfo.isObc6kwAvail == true, let v = car.evInfo.obc6kw, !invalid.contains(v) { minutes = v }
        minutesLeft = minutes
    }

    init(vin: String, name: String, image: String, soc: Double, rangeKm: Int?, rangeAcOnKm: Int? = nil, charging: Bool = false, quick: Bool = false,
         pluggedIn: Bool = false, climateOn: Bool = false, cabinTemp: Double? = nil, minutesLeft: Int? = nil, updated: Date? = nil) {
        self.vin = vin
        self.name = name
        self.image = image
        self.soc = soc
        self.rangeKm = rangeKm
        self.rangeAcOnKm = rangeAcOnKm
        self.charging = charging
        self.quick = quick
        self.pluggedIn = pluggedIn
        self.climateOn = climateOn
        self.cabinTemp = cabinTemp
        self.minutesLeft = minutesLeft
        self.updated = updated
    }

    static let sample = CarSnapshot(vin: "", name: "LEAF", image: "LeafZE1", soc: 64, rangeKm: 146, rangeAcOnKm: 132,
                                    pluggedIn: true, cabinTemp: 18, minutesLeft: 150, updated: Date())

    var finishDate: Date? {
        guard charging, let m = minutesLeft, m > 0 else { return nil }
        return (updated ?? Date()).addingTimeInterval(Double(m) * 60)
    }

    var statusText: String {
        if charging {
            if quick { return String(localized: "Quick charging") }
            return String(localized: "Charging")
        }
        if pluggedIn { return String(localized: "Plugged in") }
        return String(localized: "Parked")
    }
}

struct TripStats {
    var count: Int
    var km: Double
    var kwh: Double?
    var start: Date?

    init(_ trips: [CRMTrip]) {
        count = trips.count
        km = trips.compactMap(\.distance).reduce(0, +)
        let used = trips.compactMap(\.usedKWh)
        kwh = used.isEmpty ? nil : used.reduce(0, +)
        start = trips.map(\.startTs).min()
    }

    init(count: Int, km: Double, kwh: Double?, start: Date?) {
        self.count = count
        self.km = km
        self.kwh = kwh
        self.start = start
    }

    var whPerKm: Double? {
        guard let kwh, km > 0.5 else { return nil }
        return kwh * 1000 / km
    }
}

extension CRMTrip {
    var usedKWh: Double? {
        if let s = whEnergyStart, let e = whEnergyEnd, s > 0, e > 0 { return max(0, (s - e) / 1000) }
        if let s = bdaEnergyContentStart, let e = bdaEnergyContentEnd, s > 0, e > 0 { return max(0, Double(s - e) * 80 / 1000) }
        return nil
    }
}

// MARK: - Formatting

enum WidgetFormat {
    static func distance(_ km: Double, digits: Int = 0) -> String {
        let value = usingMile() ? km / 1.609344 : km
        return "\(value.formatted(.number.precision(.fractionLength(digits)))) \(usingMile() ? "mi" : "km")"
    }

    static func range(_ km: Int?) -> String {
        guard let km, km > 0 else { return "–" }
        return distance(Double(km))
    }

    static func efficiency(_ whPerKm: Double?) -> String {
        guard let whPerKm else { return "–" }
        let value = usingMile() ? whPerKm * 1.609344 : whPerKm
        return "\(Int(value.rounded())) \(usingMile() ? "Wh/mi" : "Wh/km")"
    }

    static func temp(_ celsius: Double) -> String {
        formatTemp(Measurement(value: celsius.rounded(), unit: .celsius))
    }

    static func duration(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

enum WidgetColors {
    static let charge = SwiftUI.Color(red: 0.20, green: 0.84, blue: 0.42)
    static let climate = SwiftUI.Color(red: 0.24, green: 0.52, blue: 1.0)
    static let hot = SwiftUI.Color(red: 1.0, green: 0.27, blue: 0.23)

    // under 0 °C blue, 0–23 °C green, 24 °C and up red
    static func cabin(_ celsius: Double) -> SwiftUI.Color {
        let rounded = celsius.rounded()
        if rounded < 0 { return climate }
        if rounded < 24 { return charge }
        return hot
    }
}
