//
//  CarStatusView.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 30.10.2026.
//
import SwiftUI
import RestAPI
import Get

struct CarStatusView: View {
    
    @Binding var car: RestAPI.Car?
    
    /// Must match the type `ActionBar` expects (same as `MainView.sendTCUCommand`).
    let sendCommand: (Int, Bool, [String: AnyJSON]?) async -> Void
    
    /// true  = inline inside MainView's ScrollView (normal phone, exactly as before)
    /// false = standalone page with its own ScrollView + pull to refresh
    var embedded: Bool = false
    
    
    var body: some View {
        if embedded {
            Group {
                content
            }
        } else {
            #if OCW_IOS27_SDK
            if #available(iOS 27.1, *) {
                VerticalToolbarActionBar(sendCommand: sendCommand, car: $car) {
                    content
                }
            } else {
                standalonePage
            }
            #else
            standalonePage
            #endif
        }
    }

    private var standalonePage: some View {
        ScrollView {
            content
        }
        .refreshable {
            await sendCommand(1, false, nil)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationBarTitleDisplayMode(.inline)
    }
    
    @ViewBuilder
    private var content: some View {
        // Header with battery and status
        PageHeader(selectedCar: $car)
        
        CarRendering(car: $car, height: (embedded ? 140 : 250)).padding(.horizontal, 5)
        
        RangeDisplay(selectedCar: $car)
        
        LeafSegmentDisplay(
            activeSegments: car?.evInfo.chargeBars ?? 0,
            isCharging: car?.evInfo.isCharging == true,
            isQuickCharging: car?.evInfo.isQuickCharging == true
        )
        .padding(.horizontal, 23)
        .frame(alignment: .center)
        
        if car?.tcuType == .ficosa2016 && car?.tcuVer == "TCU033" {
            Text(String(
                format: NSLocalizedString("Cabin Temp: %@", comment: "Homepage Cabin Temp"),
                formatTemp(Measurement(value: car?.evInfo.cabinTemp ?? 0.0, unit: .celsius), true)
            ))
        }
        
        #if OCW_IOS27_SDK
        if #available(anyAppleOS 27.1, *) {
            if (embedded) {
                ActionBar(inToolbar: false, sendCommand: sendCommand, car: $car)
            } else {
                AdaptiveActionBar(sendCommand: sendCommand, car: $car)
            }
        } else {
            ActionBar(inToolbar: false, sendCommand: sendCommand, car: $car)
        }
        #else
        ActionBar(inToolbar: false, sendCommand: sendCommand, car: $car)
        #endif
    }
}

// iOS 27 vertical toolbar - needs the Xcode 27 SDK; build with
// SWIFT_ACTIVE_COMPILATION_CONDITIONS=OCW_IOS27_SDK to enable.
#if OCW_IOS27_SDK
@available(anyAppleOS 27.1, *)
struct VerticalToolbarActionBar<Content: View>: View {
    @Environment(\.toolbarVerticalEdge) var verticalEdge
    let sendCommand: (Int, Bool, [String: AnyJSON]?) async -> Void
    @Binding var car: RestAPI.Car?
    let content: Content
    
    init(sendCommand: @escaping (Int, Bool, [String: AnyJSON]?) async -> Void, car: Binding<RestAPI.Car?>, @ViewBuilder content: () -> Content) {
        self.sendCommand = sendCommand
        self._car = car
        self.content = content()
    }
    
    var body: some View {
        ScrollView {
            content
        }
        .refreshable {
            await sendCommand(1, false, nil)
        }.toolbar {
            if (verticalEdge != nil) {
                ToolbarItem {
                    ActionBar(inToolbar: true, sendCommand: sendCommand, car: $car)
                }.axisBehavior(.verticalPreferred).sharedBackgroundVisibility(.hidden)
            }
        }
        .toolbarVerticalBehavior(.automatic)
        .defaultScrollAnchor(.center, for: .alignment)
            .navigationBarTitleDisplayMode(.inline)
    }
}

@available(anyAppleOS 27.1, *)
struct AdaptiveActionBar: View {
    @Environment(\.toolbarVerticalEdge) var verticalEdge
    let sendCommand: (Int, Bool, [String: AnyJSON]?) async -> Void
    @Binding var car: RestAPI.Car?


    var body: some View {
        if (verticalEdge == nil) {
            ActionBar(inToolbar: false, sendCommand: sendCommand, car: $car)
        }
    }
}
#endif
