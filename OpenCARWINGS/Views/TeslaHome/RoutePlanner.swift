//
//  RoutePlanner.swift
//  OpenCARWINGS
//
//  Trip planning for the LEAF / e-NV200: compatible chargers from Open Charge
//  Map, a consumption model learned from the car's own trips, and a simple
//  stop planner that says where to charge, from what % to what %, and for how
//  long.
//

import Foundation
import CoreLocation
import MapKit
import RestAPI

// MARK: - Chargers (Open Charge Map)

struct EVCharger: Identifiable, Hashable {
    let id: Int
    let name: String
    let address: String?
    let operatorName: String?
    let latitude: Double
    let longitude: Double
    /// Best CHAdeMO power, nil when the site has no CHAdeMO.
    let dcKW: Double?
    /// Best AC power on a connector this car can use, nil when none.
    let acKW: Double?
    let dcCount: Int
    let acCount: Int
    let operational: Bool?
    let cost: String?

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    var isDC: Bool { dcKW != nil }
}

private struct OCMPoi: Decodable {
    struct Address: Decodable {
        let Title: String?
        let AddressLine1: String?
        let Town: String?
        let Latitude: Double?
        let Longitude: Double?
    }
    struct Connection: Decodable {
        let ConnectionTypeID: Int?
        let PowerKW: Double?
        let Quantity: Int?
        let StatusTypeID: Int?
    }
    struct Operator: Decodable { let Title: String? }
    struct Status: Decodable { let IsOperational: Bool? }

    let ID: Int
    let AddressInfo: Address?
    let Connections: [Connection]?
    let OperatorInfo: Operator?
    let StatusType: Status?
    let UsageCost: String?
}

enum ChargerError: LocalizedError {
    case missingKey
    case badKey
    case server(Int)

    var errorDescription: String? {
        switch self {
        case .missingKey: return NSLocalizedString("An Open Charge Map API key is needed to find chargers.", comment: "")
        case .badKey: return NSLocalizedString("Open Charge Map rejected the API key.", comment: "")
        case .server(let code): return String(format: NSLocalizedString("Open Charge Map returned error %d.", comment: ""), code)
        }
    }
}

enum ChargerService {
    // Open Charge Map connection type IDs.
    static let chademo = 2
    static let type1 = 1
    static let type2Socket = 25
    static let type2Tethered = 1036

    /// Cars with a Type 2 inlet (ZE1 LEAF, 40 kWh e-NV200) can use tethered
    /// Type 2 cables; the older Type 1 cars need a socket and their own cable,
    /// or a tethered Type 1 plug.
    static func acTypes(for car: Car?) -> [Int] {
        if car?.tcuVer == "TCU033" { return [type2Socket, type2Tethered] }
        return [type2Socket, type1]
    }

    /// Chargers within `corridorKm` of the route, found by querying points
    /// spaced along it. Results are merged by site ID.
    static func chargers(along route: [CLLocationCoordinate2D], cumKm: [Double], key: String,
                         includeAC: Bool, acTypes: [Int], corridorKm: Double = 15) async throws -> [EVCharger] {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ChargerError.missingKey }
        guard let total = cumKm.last, !route.isEmpty else { return [] }

        // Sample points every ~25 km (always including both ends).
        let spacing = 25.0
        var samples: [CLLocationCoordinate2D] = []
        var nextKm = 0.0
        for (i, km) in cumKm.enumerated() where km >= nextKm {
            samples.append(route[i])
            nextKm = km + spacing
        }
        if total - (nextKm - spacing) > 5, let last = route.last { samples.append(last) }

        let types = [chademo] + (includeAC ? acTypes : [])
        var byID: [Int: EVCharger] = [:]

        // A few requests at a time to stay polite with the free API.
        let batchSize = 4
        var index = 0
        while index < samples.count {
            let batch = Array(samples[index..<min(index + batchSize, samples.count)])
            index += batchSize
            try await withThrowingTaskGroup(of: [EVCharger].self) { group in
                for point in batch {
                    group.addTask {
                        try await fetch(near: point, radiusKm: corridorKm, key: trimmed, types: types, acTypes: acTypes)
                    }
                }
                for try await list in group {
                    for c in list { byID[c.id] = c }
                }
            }
        }
        return Array(byID.values)
    }

    private static func fetch(near point: CLLocationCoordinate2D, radiusKm: Double, key: String,
                              types: [Int], acTypes: [Int]) async throws -> [EVCharger] {
        var comps = URLComponents(string: "https://api.openchargemap.io/v3/poi/")!
        comps.queryItems = [
            URLQueryItem(name: "output", value: "json"),
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "latitude", value: String(format: "%.5f", point.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.5f", point.longitude)),
            URLQueryItem(name: "distance", value: String(format: "%.0f", radiusKm)),
            URLQueryItem(name: "distanceunit", value: "KM"),
            URLQueryItem(name: "maxresults", value: "100"),
            URLQueryItem(name: "connectiontypeid", value: types.map(String.init).joined(separator: ",")),
            URLQueryItem(name: "verbose", value: "false"),
        ]
        var request = URLRequest(url: comps.url!)
        request.setValue("OpenCARWINGS-iOS", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            if http.statusCode == 401 || http.statusCode == 403 { throw ChargerError.badKey }
            throw ChargerError.server(http.statusCode)
        }
        let pois = try JSONDecoder().decode([OCMPoi].self, from: data)
        return pois.compactMap { convert($0, acTypes: acTypes) }
    }

    private static func convert(_ p: OCMPoi, acTypes: [Int]) -> EVCharger? {
        guard let lat = p.AddressInfo?.Latitude, let lon = p.AddressInfo?.Longitude else { return nil }
        let conns = p.Connections ?? []
        // Status 100+ in OCM means not operational / removed.
        let usable = conns.filter { ($0.StatusTypeID ?? 0) < 100 }
        let dc = usable.filter { $0.ConnectionTypeID == chademo }
        let ac = usable.filter { acTypes.contains($0.ConnectionTypeID ?? -1) }
        guard !dc.isEmpty || !ac.isEmpty else { return nil }
        let dcKW: Double? = dc.isEmpty ? nil : (dc.compactMap(\.PowerKW).max() ?? 50)
        let acKW: Double? = ac.isEmpty ? nil : (ac.compactMap(\.PowerKW).max() ?? 7.4)
        let town = p.AddressInfo?.Town
        let line = [p.AddressInfo?.AddressLine1, town].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        return EVCharger(
            id: p.ID,
            name: p.AddressInfo?.Title ?? town ?? NSLocalizedString("Charger", comment: ""),
            address: line.isEmpty ? nil : line,
            operatorName: p.OperatorInfo?.Title,
            latitude: lat, longitude: lon,
            dcKW: dcKW, acKW: acKW,
            dcCount: dc.reduce(0) { $0 + max($1.Quantity ?? 1, 1) },
            acCount: ac.reduce(0) { $0 + max($1.Quantity ?? 1, 1) },
            operational: p.StatusType?.IsOperational,
            cost: p.UsageCost
        )
    }
}

// MARK: - Route geometry

struct RouteGeometry {
    let coords: [CLLocationCoordinate2D]
    let cumKm: [Double]
    var totalKm: Double { cumKm.last ?? 0 }

    init(polyline: MKPolyline) {
        var pts = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: polyline.pointCount)
        polyline.getCoordinates(&pts, range: NSRange(location: 0, length: polyline.pointCount))
        // Thin very dense polylines to roughly one point per 100 m.
        var kept: [CLLocationCoordinate2D] = []
        var cum: [Double] = []
        var total = 0.0
        for p in pts {
            if let last = kept.last {
                let d = RouteGeometry.km(last, p)
                if d < 0.1 && p.latitude != pts.last?.latitude { continue }
                total += d
            }
            kept.append(p)
            cum.append(total)
        }
        coords = kept
        cumKm = cum
    }

    /// Fast equirectangular distance in km; plenty accurate at these scales.
    static func km(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let r = 6371.0
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let x = (b.longitude - a.longitude) * .pi / 180 * cos((lat1 + lat2) / 2)
        let y = lat2 - lat1
        return sqrt(x * x + y * y) * r
    }

    /// Distance along the route of the closest point, and how far off it is.
    func project(_ p: CLLocationCoordinate2D) -> (alongKm: Double, offKm: Double) {
        var best = Double.greatestFiniteMagnitude
        var along = 0.0
        for (i, c) in coords.enumerated() {
            let d = RouteGeometry.km(c, p)
            if d < best { best = d; along = cumKm[i] }
        }
        return (along, best)
    }

    func coordinate(atKm km: Double) -> CLLocationCoordinate2D? {
        guard let i = cumKm.firstIndex(where: { $0 >= km }) else { return coords.last }
        return coords[i]
    }
}

struct RouteCharger: Identifiable {
    let charger: EVCharger
    let alongKm: Double
    /// Straight-line distance from the route; the detour is counted both ways.
    let offKm: Double
    var id: Int { charger.id }
    var detourKm: Double { offKm * 2 * 1.3 }
}

// MARK: - Consumption model

struct ConsumptionModel {
    enum Source { case history, typical }

    /// Wh/km at `refSpeed`.
    var baseWhPerKm: Double
    var refSpeed: Double
    /// Extra Wh/km for every km/h above the reference speed.
    var slope: Double
    var tripCount: Int
    var source: Source

    func whPerKm(atSpeed v: Double?) -> Double {
        guard let v, v > 5 else { return baseWhPerKm }
        let value = baseWhPerKm + slope * (v - refSpeed)
        return min(max(value, baseWhPerKm * 0.75), baseWhPerKm * 1.6)
    }

    static func typical(for car: Car?) -> ConsumptionModel {
        let van = car?.vin.starts(with: "VSK") == true
        return ConsumptionModel(baseWhPerKm: van ? 195 : 160, refSpeed: 60, slope: 1.0, tripCount: 0, source: .typical)
    }

    /// Learn from the car's own trips: distance-weighted average efficiency,
    /// and a speed slope when there is enough spread in trip speeds.
    static func learn(from trips: [CRMTrip], car: Car?) -> ConsumptionModel {
        struct Sample { let km: Double; let wh: Double; let speed: Double }
        let samples: [Sample] = trips.compactMap { t in
            guard let km = t.distance, km >= 2, let wh = t.usedWhPerKm, (60...450).contains(wh) else { return nil }
            var speed = t.averageSpeed ?? 0
            if speed <= 5, t.durationSeconds > 60 { speed = km / (Double(t.durationSeconds) / 3600) }
            guard (5...160).contains(speed) else { return nil }
            return Sample(km: km, wh: wh, speed: speed)
        }
        guard samples.count >= 3 else { return typical(for: car) }

        let w = samples.reduce(0) { $0 + $1.km }
        let meanWh = samples.reduce(0) { $0 + $1.wh * $1.km } / w
        let meanV = samples.reduce(0) { $0 + $1.speed * $1.km } / w
        var slope = 1.0
        if samples.count >= 8 {
            let varV = samples.reduce(0) { $0 + $1.km * pow($1.speed - meanV, 2) } / w
            if varV > 64 {
                let cov = samples.reduce(0) { $0 + $1.km * ($1.speed - meanV) * ($1.wh - meanWh) } / w
                slope = min(max(cov / varV, 0.3), 2.5)
            }
        }
        return ConsumptionModel(baseWhPerKm: meanWh, refSpeed: meanV, slope: slope, tripCount: samples.count, source: .history)
    }
}

// MARK: - Plan

struct PlanSettings {
    var usableKWh: Double
    var startSoc: Double
    var reserveSoc: Double
    var maxChargeSoc: Double
    var whPerKm: Double
    var onboardKW: Double
    var includeAC: Bool
    var maxOffRouteKm: Double = 5
}

struct PlanStop: Identifiable {
    let id = UUID()
    let number: Int
    let site: RouteCharger
    let arriveSoc: Double
    let departSoc: Double
    let minutes: Double
    let addedKWh: Double
    let usesDC: Bool
    let powerKW: Double
    /// Driving time from the previous stop (or start) to here.
    let driveMinutes: Double
    let legKm: Double
}

struct SocPoint: Identifiable {
    let id = UUID()
    let km: Double
    let soc: Double
}

struct TripPlan {
    var stops: [PlanStop] = []
    var arrivalSoc: Double? = nil
    var finalLegKm: Double = 0
    var finalLegMinutes: Double = 0
    var totalKm: Double = 0
    var driveMinutes: Double = 0
    var chargeMinutes: Double { stops.reduce(0) { $0 + $1.minutes } }
    var profile: [SocPoint] = []
    /// Set when the destination can't be reached: where the battery would hit
    /// the reserve, and whether that's because no charger was in range.
    var stuckAtKm: Double? = nil
    var reachable: Bool { arrivalSoc != nil }
}

enum TripPlanner {
    /// Pack-side charging power for a LEAF on CHAdeMO by state of charge.
    static func dcCurve(_ soc: Double) -> Double {
        switch soc {
        case ..<50: return 44
        case ..<70: return 36
        case ..<80: return 24
        case ..<90: return 13
        default: return 6
        }
    }

    static func chargeMinutes(from a: Double, to b: Double, packKWh: Double, chargerKW: Double,
                              dc: Bool, onboardKW: Double, slowdown: Double = 1) -> Double {
        guard b > a, packKWh > 0 else { return 0 }
        var minutes = 0.0
        var s = a
        while s < b {
            let step = min(1, b - s)
            let power: Double
            if dc {
                power = min(dcCurve(s), chargerKW * 0.92) / slowdown
            } else {
                power = min(onboardKW, chargerKW) * 0.88 * (s >= 95 ? 0.5 : 1)
            }
            minutes += packKWh * step / 100 / max(power, 1) * 60
            s += step
        }
        return minutes
    }

    static func plan(geometry: RouteGeometry, driveSeconds: Double, chargers: [RouteCharger], settings: PlanSettings) -> TripPlan {
        var plan = TripPlan()
        let total = geometry.totalKm
        plan.totalKm = total
        guard total > 0, settings.usableKWh > 1 else { return plan }

        let socPerKm = settings.whPerKm / 1000 / settings.usableKWh * 100
        let minutesPerKm = driveSeconds > 0 ? driveSeconds / 60 / total : 1.0
        let reserve = settings.reserveSoc
        let usable = chargers.filter { $0.offKm <= settings.maxOffRouteKm && (settings.includeAC || $0.charger.isDC) }

        var pos = 0.0
        var soc = settings.startSoc
        var used = Set<Int>()
        var dcStops = 0
        var extraKm = 0.0
        plan.profile.append(SocPoint(km: 0, soc: soc))

        for number in 1...12 {
            let remaining = total - pos
            if soc - remaining * socPerKm >= reserve || (soc - remaining * socPerKm >= 0 && number > 1 && remaining < 5) {
                let arrive = soc - remaining * socPerKm
                plan.arrivalSoc = arrive
                plan.finalLegKm = remaining
                plan.finalLegMinutes = remaining * minutesPerKm
                plan.profile.append(SocPoint(km: total, soc: arrive))
                break
            }

            let reachKm = max(0, (soc - reserve) / socPerKm)
            let candidates = usable.filter {
                !used.contains($0.id) && $0.alongKm > pos + 2 && ($0.alongKm - pos) + $0.detourKm / 2 <= reachKm
            }
            let dc = candidates.filter { $0.charger.isDC }
            let pool = dc.isEmpty ? candidates.filter { $0.charger.acKW != nil } : dc
            // Go as far as possible, but avoid long detours and very slow sites.
            func score(_ c: RouteCharger) -> Double {
                let kw = c.charger.isDC ? (c.charger.dcKW ?? 50) : (c.charger.acKW ?? 7)
                return c.alongKm - c.detourKm * 3 + min(kw, 50) / 10
            }
            guard let pick = pool.max(by: { score($0) < score($1) }) else {
                let stuck = pos + reachKm
                plan.stuckAtKm = stuck
                plan.profile.append(SocPoint(km: min(stuck, total), soc: reserve))
                break
            }

            let legKm = pick.alongKm - pos + pick.detourKm / 2
            let arrive = soc - legKm * socPerKm
            let rejoinCost = pick.detourKm / 2 * socPerKm
            let needToFinish = reserve + (total - pick.alongKm) * socPerKm + rejoinCost + 3
            let target = min(settings.maxChargeSoc, max(needToFinish.rounded(.up), arrive + 5))
            let isDC = pick.charger.isDC
            let kw = isDC ? (pick.charger.dcKW ?? 50) : (pick.charger.acKW ?? 7)
            let slowdown = (isDC && dcStops >= 1 && settings.usableKWh >= 26) ? 1.25 : 1
            let minutes = chargeMinutes(from: arrive, to: target, packKWh: settings.usableKWh, chargerKW: kw,
                                        dc: isDC, onboardKW: settings.onboardKW, slowdown: slowdown)

            plan.stops.append(PlanStop(
                number: number, site: pick, arriveSoc: arrive, departSoc: target, minutes: minutes,
                addedKWh: (target - arrive) / 100 * settings.usableKWh, usesDC: isDC, powerKW: kw,
                driveMinutes: legKm * minutesPerKm + pick.detourKm / 2, legKm: legKm))
            plan.profile.append(SocPoint(km: pick.alongKm, soc: arrive))
            plan.profile.append(SocPoint(km: pick.alongKm, soc: target))

            used.insert(pick.id)
            if isDC { dcStops += 1 }
            extraKm += pick.detourKm
            soc = target - rejoinCost
            pos = pick.alongKm
        }

        plan.totalKm = total + extraKm
        plan.driveMinutes = driveSeconds / 60 + extraKm
        return plan
    }
}
