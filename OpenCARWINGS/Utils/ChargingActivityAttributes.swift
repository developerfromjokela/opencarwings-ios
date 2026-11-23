//
//  ChargingActivityAttributes.swift
//  OpenCARWINGS
//
//  Created by Carlos Policarpo on 23.11.2026.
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
    }

    var carName: String
    var vin: String
    var carImage: String
    var currency: String
}
