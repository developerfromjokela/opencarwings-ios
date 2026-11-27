//
//  ChargingActivityController.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import Foundation
import ActivityKit
import RestAPI

@MainActor
enum ChargingActivityController {
    private static var lastState: ChargingActivityAttributes.ContentState? = nil

    static func sync(_ car: Car?) {
        guard let car, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let current = Activity<ChargingActivityAttributes>.activities.first { $0.attributes.vin == car.vin }

        // car can still report charging at 100%
        let full = car.evInfo.isQuickCharging != true && car.socValue >= 100
        if car.isChargingNow && !full {
            let state = makeState(car, previous: current?.content.state)
            if state == lastState, current != nil { return }
            lastState = state
            let stale = (state.endDate ?? Date()).addingTimeInterval(10 * 60)
            let content = ActivityContent(state: state, staleDate: stale)
            if let current {
                Task { await current.update(content) }
            } else {
                let image = car.color?.rawValue.starts(with: "l2_") == true || car.tcuVer == "TCU033" ? "LeafZE1" : "Leaf"
                let attributes = ChargingActivityAttributes(carName: car.nickname ?? car.modelName, vin: car.vin,
                                                            carImage: image, currency: ChargingPrices.currency)
                _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
            }
        } else if let current {
            ChargeRate.reset(car.vin)
            var state = current.content.state
            state.soc = car.socValue
            state.costSoFar = ChargingPrices.cost(fromSoc: state.startSoc, toSoc: car.socValue,
                                                  packKWh: car.packKWh > 1 ? car.packKWh : 20,
                                                  kind: state.isQuick ? .dc : ChargingPrices.kind(for: car))
            state.costTotal = state.costSoFar
            state.finished = true
            state.endDate = nil
            state.updatedAt = Date()
            lastState = nil
            let content = ActivityContent(state: state, staleDate: nil)
            Task { await current.end(content, dismissalPolicy: .after(Date().addingTimeInterval(20 * 60))) }
        } else if !car.isChargingNow {
            ChargeRate.reset(car.vin)
        }
    }

    private static func makeState(_ car: Car, previous: ChargingActivityAttributes.ContentState?) -> ChargingActivityAttributes.ContentState {
        let quick = car.evInfo.isQuickCharging == true
        let soc = car.socValue
        let target: Double = quick ? 80 : 100
        var end: Date? = nil
        let updated = car.evInfo.lastUpdated ?? Date()

        let pack = car.packKWh > 1 ? car.packKWh : 20
        let onboard = car.evInfo.isObc6kwAvail == true ? 6.6 : 3.6
        // measured rate first, then the charger the owner set for home, then the car's own estimate
        let rate = quick ? nil : ChargeRate.measure(car)
        let homeKW = !quick && ChargingPrices.kind(for: car) == .home ? HomeCharger.current.kW : nil

        if let kw = rate, soc < target {
            let minutes = TripPlanner.chargeMinutes(from: soc, to: target, packKWh: pack, chargerKW: kw, dc: false, onboardKW: kw)
            end = updated.addingTimeInterval(minutes * 60)
        } else if let kw = homeKW, soc < target {
            let minutes = TripPlanner.chargeMinutes(from: soc, to: target, packKWh: pack, chargerKW: kw, dc: false, onboardKW: onboard)
            end = updated.addingTimeInterval(minutes * 60)
        } else if !quick, let minutes = car.chargeMinutesLeft, minutes > 0 {
            end = updated.addingTimeInterval(Double(minutes) * 60)
        } else if soc < target {
            let minutes = TripPlanner.chargeMinutes(from: soc, to: target, packKWh: pack, chargerKW: quick ? 50 : onboard,
                                                    dc: quick, onboardKW: onboard)
            end = updated.addingTimeInterval(minutes * 60)
        }
        if let e = end, e < Date(), let prev = previous?.endDate, prev > Date() { end = prev }

        let startSoc = min(previous?.startSoc ?? soc, soc)
        let kind = ChargingPrices.kind(for: car)
        let soFar = ChargingPrices.cost(fromSoc: startSoc, toSoc: soc, packKWh: pack, kind: kind)
        let total = ChargingPrices.cost(fromSoc: startSoc, toSoc: max(target, soc), packKWh: pack, kind: kind)

        return ChargingActivityAttributes.ContentState(
            soc: soc, startSoc: startSoc, targetSoc: target, isQuick: quick, endDate: end,
            rangeKm: car.evInfo.rangeAcoff, updatedAt: updated, finished: false,
            costSoFar: soFar, costTotal: total, rateKW: rate)
    }
}
