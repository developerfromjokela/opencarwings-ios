//
//  ChargingPrices.swift
//  OpenCARWINGS
//
//  The user's electricity prices, shared by the Charging costs screen and the
//  charging Live Activity. Home charging defaults to Norgespris through an
//  Elaway charger in a housing association: the fixed Norgespris energy price
//  plus the per-kWh markup the board sets in Elaway (which normally covers
//  grid rent and taxes), and Elaway's monthly subscription on top.
//

import Foundation
import CoreLocation
import RestAPI

enum ChargingKind: String, CaseIterable {
    case home, publicAC, dc
}

enum ChargingPrices {
    enum Key {
        static let homeMode = "cost.homeMode"          // 0 = Norgespris + Elaway, 1 = fixed price
        static let homeFixed = "cost.home"
        static let norgespris = "cost.norgespris"      // incl. VAT
        static let markup = "cost.elawayMarkup"        // incl. VAT
        static let addGrid = "cost.addGrid"
        static let gridEnergy = "cost.gridEnergy"      // nettleie energiledd, incl. VAT
        static let taxes = "cost.taxes"                // elavgift + Enova, incl. VAT
        static let subscription = "cost.subscription"  // per month
        static let publicAC = "cost.publicAC"
        static let dc = "cost.dc"
        static let homeLat = "cost.homeLat"
        static let homeLon = "cost.homeLon"
    }

    enum Default {
        static let homeMode = 0
        static let homeFixed = 1.5
        /// 40 øre/kWh + 25% VAT, the 2026 Norgespris in southern Norway.
        static let norgespris = 0.50
        static let markup = 0.70
        static let gridEnergy = 0.30
        /// Elavgift 7.13 øre + Enova 1 øre, plus 25% VAT (2026).
        static let taxes = 0.10
        static let subscription = 89.0
        static let publicAC = 3.5
        static let dc = 5.0
    }

    /// Grid energy is more than what reaches the pack.
    static func lossFactor(_ kind: ChargingKind) -> Double { kind == .dc ? 1.07 : 1.12 }

    static func homePerKWh(mode: Int, fixed: Double, norgespris: Double, markup: Double,
                           addGrid: Bool, grid: Double, taxes: Double) -> Double {
        if mode == 1 { return fixed }
        return norgespris + markup + (addGrid ? grid + taxes : 0)
    }

    // MARK: Stored values

    private static var defaults: UserDefaults { .standard }

    private static func double(_ key: String, _ fallback: Double) -> Double {
        defaults.object(forKey: key) == nil ? fallback : defaults.double(forKey: key)
    }

    static var currency: String { Locale.current.currency?.identifier ?? "NOK" }

    static var home: Double {
        homePerKWh(mode: defaults.object(forKey: Key.homeMode) == nil ? Default.homeMode : defaults.integer(forKey: Key.homeMode),
                   fixed: double(Key.homeFixed, Default.homeFixed),
                   norgespris: double(Key.norgespris, Default.norgespris),
                   markup: double(Key.markup, Default.markup),
                   addGrid: defaults.bool(forKey: Key.addGrid),
                   grid: double(Key.gridEnergy, Default.gridEnergy),
                   taxes: double(Key.taxes, Default.taxes))
    }

    static func price(_ kind: ChargingKind) -> Double {
        switch kind {
        case .home: return home
        case .publicAC: return double(Key.publicAC, Default.publicAC)
        case .dc: return double(Key.dc, Default.dc)
        }
    }

    static var homeLocation: CLLocation? {
        let lat = double(Key.homeLat, 0), lon = double(Key.homeLon, 0)
        guard lat != 0 || lon != 0 else { return nil }
        return CLLocation(latitude: lat, longitude: lon)
    }

    /// Home when within 300 m of the saved home (or no home saved), public otherwise.
    static func acKind(latitude: Double?, longitude: Double?) -> ChargingKind {
        guard let home = homeLocation else { return .home }
        guard let lat = latitude, let lon = longitude, lat != 0 || lon != 0 else { return .home }
        return CLLocation(latitude: lat, longitude: lon).distance(from: home) <= 300 ? .home : .publicAC
    }

    static func kind(for car: Car) -> ChargingKind {
        if car.evInfo.isQuickCharging == true { return .dc }
        if car.location.isHome == true { return .home }
        return acKind(latitude: Double(car.location.lat ?? ""), longitude: Double(car.location.lon ?? ""))
    }

    /// Cost of moving the pack from one SOC to another.
    static func cost(fromSoc a: Double, toSoc b: Double, packKWh: Double, kind: ChargingKind) -> Double {
        max(0, b - a) / 100 * packKWh * lossFactor(kind) * price(kind)
    }
}
