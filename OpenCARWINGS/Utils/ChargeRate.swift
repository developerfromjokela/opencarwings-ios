//
//  ChargeRate.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 27.11.2026.
//

import Foundation
import RestAPI

// The charger the owner usually uses at home, for the finish time before a rate is measured
enum HomeCharger: Int, CaseIterable, Identifiable {
    case auto = 0, socket = 1, wallbox16 = 2, wallbox32 = 3

    static let key = "charge.homeCharger"

    var id: Int { rawValue }

    // Power at the wall, single phase 230 V
    var kW: Double? {
        switch self {
        case .auto: return nil
        case .socket: return 2.3
        case .wallbox16: return 3.7
        case .wallbox32: return 7.4
        }
    }

    var title: String {
        switch self {
        case .auto: return NSLocalizedString("Car's estimate", comment: "")
        case .socket: return NSLocalizedString("Home socket (10 A)", comment: "")
        case .wallbox16: return NSLocalizedString("Wallbox 16 A", comment: "")
        case .wallbox32: return NSLocalizedString("Wallbox 32 A", comment: "")
        }
    }

    static var current: HomeCharger {
        HomeCharger(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .auto
    }
}

// The car never says how fast it charges. The energy in the pack does change between updates,
// so the rate is measured from that while a charge runs.
enum ChargeRate {
    private struct Sample: Codable { let t: Date; let wh: Double }

    private static let window: TimeInterval = 60 * 60
    private static let minSpan: TimeInterval = 10 * 60
    private static let minWh = 240.0        // three GIDs, below that it's rounding
    private static let efficiency = 0.88    // wall to pack on the onboard charger

    private static func key(_ vin: String) -> String { "charge.samples.\(vin)" }

    private static func load(_ vin: String) -> [Sample] {
        guard let data = UserDefaults.standard.data(forKey: key(vin)) else { return [] }
        return (try? JSONDecoder().decode([Sample].self, from: data)) ?? []
    }

    private static func save(_ samples: [Sample], _ vin: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(samples), forKey: key(vin))
    }

    static func energyWh(_ car: Car) -> Double? {
        if let wh = car.evInfo.whContent, wh > 0 { return wh }
        if let gids = car.evInfo.gids, gids > 0 { return Double(gids * 80) }
        return nil
    }

    // Adds the car's latest reading and returns the measured power at the wall in kW, if there's enough to go on
    static func measure(_ car: Car) -> Double? {
        guard let wh = energyWh(car), let at = car.evInfo.lastUpdated else { return nil }
        var samples = load(car.vin)
        // A new charge, a gap, or energy going down means the old readings say nothing about this one
        if let last = samples.last, wh < last.wh - 80 || at.timeIntervalSince(last.t) > 3 * 3600 { samples = [] }
        if samples.last?.t != at { samples.append(Sample(t: at, wh: wh)) }
        samples = Array(samples.filter { at.timeIntervalSince($0.t) <= window * 2 }.suffix(30))
        save(samples, car.vin)

        guard let first = samples.first(where: { at.timeIntervalSince($0.t) <= window && at.timeIntervalSince($0.t) >= minSpan })
                ?? samples.first(where: { at.timeIntervalSince($0.t) >= minSpan }) else { return nil }
        let span = at.timeIntervalSince(first.t), gained = wh - first.wh
        guard span >= minSpan, gained >= minWh else { return nil }
        let wall = gained / span * 3600 / 1000 / efficiency
        return (0.8...8).contains(wall) ? wall : nil
    }

    static func reset(_ vin: String) {
        UserDefaults.standard.removeObject(forKey: key(vin))
    }
}
