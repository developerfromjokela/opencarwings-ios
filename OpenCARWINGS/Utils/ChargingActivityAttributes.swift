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
        var targetSoc: Double
        var isQuick: Bool
        /// Estimated time the charge reaches `targetSoc`; nil when unknown.
        var endDate: Date?
        var rangeKm: Int?
        var updatedAt: Date
        var finished: Bool
    }

    var carName: String
    var vin: String
}
