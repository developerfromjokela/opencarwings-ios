//
//  ChargingActivityAttributes.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import Foundation
import ActivityKit

struct ChargingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var soc: Double
        var startSoc: Double
        var targetSoc: Double
        var isQuick: Bool
        var endDate: Date?
        var rangeKm: Int?
        var updatedAt: Date
        var finished: Bool
        var costSoFar: Double?
        var costTotal: Double?
        // Power at the wall measured from the energy going into the pack, nil until there's enough to go on
        var rateKW: Double? = nil
    }

    var carName: String
    var vin: String
    var carImage: String
    var currency: String
}
