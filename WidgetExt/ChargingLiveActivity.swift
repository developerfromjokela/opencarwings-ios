//
//  ChargingLiveActivity.swift
//  WidgetExt
//
//  Lock screen and Dynamic Island view while the car is charging: the car
//  with a charging bolt, %, range, time left, ready time and what it costs.
//

import ActivityKit
import WidgetKit
import SwiftUI

private let chargeGreen = Color(red: 0.20, green: 0.84, blue: 0.42)

struct ChargingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ChargingActivityAttributes.self) { context in
            ChargingLockScreenView(attributes: context.attributes, state: context.state, stale: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CarWithBolt(image: context.attributes.carImage, finished: context.state.finished, height: 44)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(Int(context.state.soc))%")
                            .font(.title2.weight(.semibold).monospacedDigit())
                        RemainingText(state: context.state, stale: context.isStale)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        SocBar(soc: context.state.soc, target: context.state.targetSoc)
                        HStack {
                            Text(subtitle(context.state))
                            Spacer()
                            if let cost = costLine(context.state, currency: context.attributes.currency) {
                                Text(cost)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                CarWithBolt(image: context.attributes.carImage, finished: context.state.finished, height: 20)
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

private func money(_ v: Double, _ currency: String) -> String {
    v.formatted(.currency(code: currency).precision(.fractionLength(v >= 100 ? 0 : 2)))
}

/// "12,40 kr so far · ≈ 31 kr total", or the final cost when finished.
private func costLine(_ state: ChargingActivityAttributes.ContentState, currency: String) -> String? {
    guard let soFar = state.costSoFar else { return nil }
    if state.finished {
        return String(format: NSLocalizedString("Cost %@", comment: ""), money(soFar, currency))
    }
    guard let total = state.costTotal, total > soFar + 0.5 else {
        return String(format: NSLocalizedString("%@ so far", comment: ""), money(soFar, currency))
    }
    return String(format: NSLocalizedString("%@ so far · ≈ %@ total", comment: ""), money(soFar, currency), money(total, currency))
}

/// The car picture with a charging bolt badge on its corner.
private struct CarWithBolt: View {
    var image: String
    var finished: Bool
    var height: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: height * 0.15) {
            Image(image)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: height)
                .foregroundStyle(.white)
            Image(systemName: finished ? "checkmark.circle.fill" : "bolt.fill")
                .font(.system(size: height * 0.62, weight: .bold))
                .foregroundStyle(chargeGreen)
        }
    }
}

private struct RemainingText: View {
    var state: ChargingActivityAttributes.ContentState
    var stale: Bool = false

    var body: some View {
        if state.finished {
            Text("Done")
        } else if stale {
            Text("Open app to update")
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
    var stale: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                CarWithBolt(image: attributes.carImage, finished: state.finished, height: 44)
                Text(attributes.carName)
                    .font(.headline)
                    .lineLimit(1)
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
                    RemainingText(state: state, stale: stale)
                        .font(.title3.weight(.medium).monospacedDigit())
                    if !state.finished, !stale, let end = state.endDate {
                        Text(String(format: NSLocalizedString("Ready around %@", comment: ""),
                                    end.formatted(date: .omitted, time: .shortened)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            SocBar(soc: state.soc, target: state.targetSoc)
            HStack {
                if let cost = costLine(state, currency: attributes.currency) {
                    Label(cost, systemImage: "creditcard")
                        .font(.caption.weight(.medium))
                }
                Spacer()
                Text(String(format: NSLocalizedString("Updated %@", comment: ""),
                            state.updatedAt.formatted(date: .omitted, time: .shortened)))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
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
