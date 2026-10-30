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


func fmt(_ v: Double?, _ unit: String = "", digits: Int = 0) -> String {
   guard let v else { return "–" }
   let s = v.formatted(.number.precision(.fractionLength(digits)))
   return unit.isEmpty ? s : "\(s) \(unit)"
}

func fmt(_ v: Int?, _ unit: String = "") -> String {
   fmt(v.map(Double.init), unit)
}

/// HH:MM like the web viewer. Assumes the API value is in seconds.
func fmtHHMM(_ seconds: Int?) -> String {
   guard let seconds else { return "–" }
   return String(format: "%02d:%02d", seconds / 3600, (seconds % 3600) / 60)
}

// MARK: - Localised formatting (built on the project's localization utils)

func formatSpeed(_ kmh: Double?, digits: Int = 1) -> String {
   guard let kmh else { return "–" }
   return usingMile()
       ? fmt(kmh * 0.621371, "mph", digits: digits)
       : fmt(kmh, "km/h", digits: digits)
}

func efficiencyUnit() -> String { usingMile() ? "Wh/mi" : "Wh/km" }

func formatEfficiency(_ whPerKm: Double?) -> String {
   guard let whPerKm else { return "–" }
   return fmt(usingMile() ? whPerKm * 1.609344 : whPerKm, efficiencyUnit(), digits: 1)
}

/// Trip distances need decimals, unlike `formatDistance` (0 digits).
func fmtDistance(_ km: Double?, digits: Int = 2) -> String {
   guard let km else { return "–" }
   let m = correctUnits(Measurement(value: km, unit: UnitLength.kilometers))
   return m.formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                   numberFormatStyle: .number.precision(.fractionLength(digits))))
}

func fmtOdometer(_ km: Int?) -> String {
   guard let km else { return "–" }
   return formatDistance(Measurement(value: Double(km), unit: UnitLength.kilometers))
}

func fmtTemp(_ celsius: Double?, limit: Bool = false) -> String {
   guard let celsius else { return "–" }
   return formatTemp(Measurement(value: celsius, unit: UnitTemperature.celsius), limit)
}

func fmtPercent(_ v: Double?) -> String {
   v.map { formatPercentageValue(value: $0) } ?? "–"
}

func fmtPercent(_ v: Int?) -> String {
   fmtPercent(v.map(Double.init))
}
