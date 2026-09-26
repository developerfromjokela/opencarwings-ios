//
//  DistanceUtils.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 20.8.2026.
//

import Foundation


func usingMile() -> Bool {
    let locale = Locale.current
    if locale.measurementSystem == .uk || locale.measurementSystem == .us{
        return true
    }
    return false
}


func correctUnits(_ value: Measurement<Dimension>) -> Measurement<Dimension> {
    if usingMile() {
        return value.converted(to: UnitLength.miles)
    }
    return value
}

func correctTemps(_ value: Measurement<UnitTemperature>) -> Measurement<UnitTemperature> {
    return value.converted(to: .init(forLocale: Locale.current))
}

func formatDistance(_ value: Measurement<Dimension>) -> String {
    let converted = correctUnits(value)
    return converted.formatted(.measurement(width: .abbreviated, usage: .general, numberFormatStyle: .number.precision(.fractionLength(0))))
}


func formatTemp(_ value: Measurement<UnitTemperature>, _ limit: Bool = false) -> String {
    let converted = correctTemps(value)

    if limit {
        let celsiusValue = value.converted(to: .celsius).value
        if celsiusValue >= 87.5 || celsiusValue <= -40 {
            let formatter = MeasurementFormatter()
            formatter.unitStyle = .short
            let unitString = formatter.string(from: converted.unit)
            return "-- \(unitString)"
        }
    }

    return converted.formatted(.measurement(width: .abbreviated, usage: .weather))
}

func convertTirePressure(valueKpa: Double) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.maximumFractionDigits = 2
    formatter.minimumFractionDigits = 0
    formatter.locale = Locale.current

    if usingMile() {
        let psi = valueKpa * 0.1450377377
        formatter.maximumFractionDigits = 0
        formatter.minimumFractionDigits = 0
        let formatted = formatter.string(from: NSNumber(value: psi)) ?? "\(Int(psi.rounded()))"
        return "\(formatted) \(NSLocalizedString("PSI", comment: "Tire pressure unit - PSI"))"
    }

    let bar = valueKpa * 0.01
    let formatted = formatter.string(from: NSNumber(value: bar)) ?? String(format: "%.2f", bar)
    return "\(formatted) \(NSLocalizedString("Bar", comment: "Tire pressure unit - Bar"))"
}

func formatPercentageValue(value: Double) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.maximumFractionDigits = 1
    formatter.minimumFractionDigits = 0
    formatter.locale = Locale.current
    return "\(formatter.string(from: NSNumber(value: value)) ?? String(format: "%.1f", round(10 * value) / 10))%"
}
