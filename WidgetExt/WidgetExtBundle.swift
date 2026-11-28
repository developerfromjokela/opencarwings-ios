//
//  WidgetExtBundle.swift
//  WidgetExt
//
//  Created by Ruben Mkrtumyan on 31.12.2025.
//

import WidgetKit
import SwiftUI

@main
struct WidgetExtBundle: WidgetBundle {
    var body: some Widget {
        CarChargeWidget()
        CarRangeWidget()
        CarClimateWidget()
        CarChargingWidget()
        CarDashboardWidget()
        CarTripWidget()
        if #available(iOS 18.0, *) {
            ClimateControl()
            RefreshControl()
        }
        ChargingLiveActivity()
    }
}
