//
//  TripPreview.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 25.10.2026.
//

import SwiftUI
import RestAPI


struct TripPreview: View {
    let trip: CRMTrip
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(trip.startTs.formatted(date: .abbreviated, time: .shortened))
                    .font(.headline)
                Spacer()
                Text(formatDistance(Measurement(value: trip.distance ?? 0, unit: UnitLength.kilometers)))
                    .font(.headline.monospacedDigit())
            }

            HStack(spacing: 16) {
                Label(duration, systemImage: "clock")
                if let speed = trip.averageSpeed {
                    Label(formatDistance(Measurement(value: Double(speed), unit: UnitSpeed.kilometersPerHour)), systemImage: "speedometer")
                }
                if let kwh = consumedKWh {
                    Label(String(format: "%.1f kWh", kwh), systemImage: "bolt.batteryblock")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.gray.opacity(0.1))
        .cornerRadius(8)
    }
    
    private var duration: String {
        Duration.seconds(trip.endTs.timeIntervalSince(trip.startTs))
            .formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    private var consumedKWh: Double? {
        if let s = trip.whEnergyStart, let e = trip.whEnergyEnd, s > e {
            return (s - e) / 1000
        }
        if let s = trip.bdaEnergyContentStart, let e = trip.bdaEnergyContentEnd, s > e {
            return Double(s - e) * 80 / 1000
        }
        return nil
    }
}

#Preview {
    TripPreview(trip: CRMTrip(
        averageSpeed: 40.5, startTs: .now, endTs: .distantFuture, whEnergyStart: 15000, whEnergyEnd: 10000, car: 0
    ))
}
