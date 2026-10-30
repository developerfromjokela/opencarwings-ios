//
//  ABSEvent.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 26.10.2026.
//

import SwiftUI
import RestAPI
import MapKit

struct ExcessiveRecord: View {
    let timestamp: Date?
    let value: String

    var body: some View {
        HStack(spacing: 0) {
            Text(timestamp?.formatted(date: .abbreviated, time: .shortened) ?? "N/A")
                .font(.headline)
            Spacer(minLength: 0)
            Text(value)
        }
    }
}

struct ExcessiveAirconRecord: View {
    let record: CRMExcessiveAirconRecord
    
    var body: some View {
        ExcessiveRecord(timestamp: record.start, value: "\(String(format: "%.2f", (record.consumption ?? 0)/1000)) kWh")
    }
}

struct ExcessiveIdlingRecord: View {
    let record: CRMExcessiveIdlingRecord
    
    var body: some View {
        ExcessiveRecord(timestamp: record.start, value: fmtHHMM(record.duration ?? 2047))
    }
}
