//
//  CarIntents.swift
//  OpenCARWINGS
//
//  Siri and Shortcuts actions: battery status, climate, charging, refresh.
//  They run without opening the app, using the signed-in account from the
//  shared keychain and the car that was last open in the app.
//

import Foundation
import AppIntents
import RestAPI
import Get
import KeychainAccess

struct IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource

    static let notSignedIn = IntentFailure(localizedStringResource: "Open the app and sign in first.")
    static let server = IntentFailure(localizedStringResource: "Could not reach the server. Try again later.")
}

enum IntentAPI {
    private static func value(_ key: String) -> String {
        (try? KeychainConfig.keychain().get(key)) ?? ""
    }

    private static func store(_ key: String, _ v: String) {
        try? KeychainConfig.keychain().set(v, key: key)
    }

    static var vin: String? {
        let v = value("last_active_car")
        return v.isEmpty ? nil : v
    }

    static func authorized<T>(_ request: (APIClient) async throws -> T) async throws -> T {
        var server = value("ocw_server")
        if server.isEmpty { server = "https://opencarwings.viaaq.eu" }
        let token = value("ocw_access_token")
        guard !token.isEmpty else { throw IntentFailure.notSignedIn }
        let client = OCWAPIClientFactory.createAPIClient(server, token)
        do {
            return try await request(client)
        } catch let e as OCWAPIError {
            let result = await SessionHandler.checkAndRenewSession(client, e, value("ocw_refresh_token"), token)
            switch result {
            case let .ok(newToken):
                guard let newToken else { throw IntentFailure.server }
                store("ocw_access_token", newToken.access ?? "")
                store("ocw_refresh_token", newToken.refresh ?? "")
                return try await request(OCWAPIClientFactory.createAPIClient(server, newToken.access ?? ""))
            case .invalidRefreshToken:
                throw IntentFailure.notSignedIn
            default:
                throw IntentFailure.server
            }
        } catch let e as IntentFailure {
            throw e
        } catch {
            throw IntentFailure.server
        }
    }

    static func car() async throws -> Car {
        guard let vin else { throw IntentFailure.notSignedIn }
        return try await authorized { client in
            try await client.send(Paths.api.car.vin(vin).get).value
        }
    }

    /// Sends a TCU command and returns the server's message when it refuses.
    static func command(_ type: Int) async throws -> String? {
        guard let vin else { throw IntentFailure.notSignedIn }
        let response = try await authorized { client in
            try await client.send(Paths.api.command.vin(vin).post(.init(commandType: Double(type), commandPayload: nil, commandPin: nil))).value
        }
        return response.car.isCommandRequested == false ? response.message : nil
    }

    static func name(_ car: Car) -> String { car.nickname ?? car.modelName }
}

struct BatteryStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Battery status"
    static var description = IntentDescription("Tells you the car's charge, range and whether it is charging.")

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let car = try await IntentAPI.car()
        let soc = Int(car.socValue.rounded())
        var text = String(format: NSLocalizedString("%@ is at %d%%", comment: ""), IntentAPI.name(car), soc)
        if let range = car.evInfo.rangeAcoff, range > 0 {
            let value = usingMile() ? Int(Double(range) / 1.609344) : range
            text += String(format: NSLocalizedString(", about %d %@ of range", comment: ""), value, usingMile() ? "miles" : "km")
        }
        if car.isChargingNow {
            text += NSLocalizedString(", and charging", comment: "")
            if let minutes = car.chargeMinutesLeft, minutes > 0 {
                text += String(format: NSLocalizedString(" – about %@ left", comment: ""), formatMinutes(minutes))
            }
        } else if car.evInfo.isPluggedIn == true {
            text += NSLocalizedString(", plugged in", comment: "")
        }
        text += "."
        if let updated = relativeTime(car.evInfo.lastUpdated) {
            text += " " + String(format: NSLocalizedString("Updated %@.", comment: ""), updated)
        }
        return .result(value: soc, dialog: IntentDialog(stringLiteral: text))
    }
}

private func commandResult(_ type: Int, done: String) async throws -> some IntentResult & ProvidesDialog {
    if let refused = try await IntentAPI.command(type) {
        return .result(dialog: IntentDialog(stringLiteral: refused))
    }
    return .result(dialog: IntentDialog(stringLiteral: done))
}

struct StartClimateIntent: AppIntent {
    static var title: LocalizedStringResource = "Start climate"
    static var description = IntentDescription("Turns on heating or A/C in the car.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await commandResult(3, done: NSLocalizedString("Climate is starting. It can take a minute to reach the car.", comment: ""))
    }
}

struct StopClimateIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop climate"
    static var description = IntentDescription("Turns off heating or A/C in the car.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await commandResult(4, done: NSLocalizedString("Turning climate off.", comment: ""))
    }
}

struct StartChargingIntent: AppIntent {
    static var title: LocalizedStringResource = "Start charging"
    static var description = IntentDescription("Starts charging when the car is plugged in.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await commandResult(2, done: NSLocalizedString("Asked the car to start charging.", comment: ""))
    }
}

struct RefreshCarIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh car data"
    static var description = IntentDescription("Asks the car to send fresh battery and status data.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await commandResult(1, done: NSLocalizedString("Asked the car for new data.", comment: ""))
    }
}

struct CarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: BatteryStatusIntent(),
                    phrases: ["What's my battery in \(.applicationName)",
                              "\(.applicationName) battery",
                              "How much charge in \(.applicationName)"],
                    shortTitle: "Battery status",
                    systemImageName: "battery.75")
        AppShortcut(intent: StartClimateIntent(),
                    phrases: ["Warm up \(.applicationName)",
                              "Start climate in \(.applicationName)",
                              "Preheat \(.applicationName)"],
                    shortTitle: "Start climate",
                    systemImageName: "fan")
        AppShortcut(intent: StopClimateIntent(),
                    phrases: ["Stop climate in \(.applicationName)",
                              "Turn off \(.applicationName) climate"],
                    shortTitle: "Stop climate",
                    systemImageName: "fan.slash")
        AppShortcut(intent: StartChargingIntent(),
                    phrases: ["Start charging \(.applicationName)",
                              "Charge \(.applicationName)"],
                    shortTitle: "Start charging",
                    systemImageName: "bolt")
        AppShortcut(intent: RefreshCarIntent(),
                    phrases: ["Refresh \(.applicationName)",
                              "Update \(.applicationName)"],
                    shortTitle: "Refresh",
                    systemImageName: "arrow.clockwise")
    }
}
