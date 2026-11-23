//
//  ChargingLiveActivity.swift
//  WidgetExt
//
//  Lock screen and Dynamic Island view while the car is charging.
//

import ActivityKit
import WidgetKit
import SwiftUI

private let chargeGreen = Color(red: 0.20, green: 0.84, blue: 0.42)

struct ChargingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ChargingActivityAttributes.self) { context in
            ChargingLockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.state.finished ? "checkmark.circle.fill" : "bolt.fill")
                            .foregroundStyle(chargeGreen)
                        Text("\(Int(context.state.soc))%")
                            .font(.title2.weight(.semibold).monospacedDigit())
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RemainingText(state: context.state)
                        .font(.title3.weight(.medium).monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        SocBar(soc: context.state.soc, target: context.state.targetSoc)
                        HStack {
                            Text(context.attributes.carName)
                            Spacer()
                            Text(subtitle(context.state))
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "bolt.fill").foregroundStyle(chargeGreen)
            } compactTrailing: {
                Text("\(Int(context.state.soc))%")
                    .monospacedDigit()
                    .foregroundStyle(chargeGreen)
            } minimal: {
                Image(systemName: "bolt.fill").foregroundStyle(chargeGreen)
            }
            .keylineTint(chargeGreen)
        }
    }
}

private func subtitle(_ state: ChargingActivityAttributes.ContentState) -> String {
    if state.finished { return NSLocalizedString("Charging stopped", comment: "") }
    let kind = state.isQuick ? NSLocalizedString("Quick charging", comment: "") : NSLocalizedString("Charging", comment: "")
    return String(format: NSLocalizedString("%@ to %d%%", comment: ""), kind, Int(state.targetSoc))
}

private struct RemainingText: View {
    var state: ChargingActivityAttributes.ContentState

    var body: some View {
        if state.finished {
            Text("Done")
        } else if let end = state.endDate, end > Date() {
            Text(timerInterval: Date()...end, countsDown: true, showsHours: true)
        } else {
            Text("Almost done")
        }
    }
}

private struct SocBar: View {
    var soc: Double
    var target: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18))
                Capsule()
                    .fill(chargeGreen)
                    .frame(width: max(6, geo.size.width * min(soc, 100) / 100))
                Rectangle()
                    .fill(Color.white.opacity(0.7))
                    .frame(width: 2)
                    .offset(x: geo.size.width * min(target, 100) / 100 - 1)
            }
        }
        .frame(height: 8)
    }
}

private struct ChargingLockScreenView: View {
    var attributes: ChargingActivityAttributes
    var state: ChargingActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: state.finished ? "checkmark.circle.fill" : "bolt.car.fill")
                    .foregroundStyle(chargeGreen)
                Text(attributes.carName)
                    .font(.headline)
                Spacer()
                Text(subtitle(state))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text("\(Int(state.soc))%")
                    .font(.system(size: 38, weight: .semibold, design: .rounded).monospacedDigit())
                if let range = state.rangeKm, range > 0 {
                    Text(rangeText(range))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    RemainingText(state: state)
                        .font(.title3.weight(.medium).monospacedDigit())
                    if !state.finished, let end = state.endDate {
                        Text(String(format: NSLocalizedString("Ready around %@", comment: ""),
                                    end.formatted(date: .omitted, time: .shortened)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            SocBar(soc: state.soc, target: state.targetSoc)
            Text(String(format: NSLocalizedString("Updated %@", comment: ""),
                        state.updatedAt.formatted(date: .omitted, time: .shortened)))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .foregroundStyle(.white)
    }

    private func rangeText(_ km: Int) -> String {
        if Locale.current.measurementSystem == .us || Locale.current.measurementSystem == .uk {
            return "\(Int(Double(km) / 1.609344)) mi"
        }
        return "\(km) km"
    }
}
