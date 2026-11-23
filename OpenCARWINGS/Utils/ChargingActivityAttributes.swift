//
//  ChargingActivityAttributes.swift
//  OpenCARWINGS
//
//  Shared between the app (starts/updates the activity) and the widget
//  extension (draws it on the lock screen and in the Dynamic Island).
//

import Foundation
import ActivityKit

struct ChargingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var soc: Double
        var startSoc: Double
        var targetSoc: Double
        var isQuick: Bool
        /// Estimated time the charge reaches `targetSoc`; nil when unknown.
        var endDate: Date?
        var rangeKm: Int?
        var updatedAt: Date
        var finished: Bool
        /// Cost of the energy added so far, and the estimate for the whole charge.
        var costSoFar: Double?
        var costTotal: Double?
    }

    var carName: String
    var vin: String
    /// Asset name in the widget catalogue: "LeafZE1" or "Leaf".
    var carImage: String
    var currency: String
}
