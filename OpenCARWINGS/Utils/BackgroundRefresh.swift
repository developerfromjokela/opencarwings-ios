//
//  BackgroundRefresh.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 26.11.2026.
//

import Foundation
import BackgroundTasks
import WidgetKit
import RestAPI

enum BackgroundRefresh {
    static let identifier = "no.policarpo.opencarwings.refresh"
    private static let seenKey = "bg_last_alert_id"

    // Must run before the app has finished launching
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            schedule()
            let work = Task {
                let ok = await run()
                task.setTaskCompleted(success: ok)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    // iOS treats the date as a lower bound and picks the actual time itself
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func run() async -> Bool {
        guard let vin = IntentAPI.vin else { return false }
        do {
            let alerts: [AlertHistoryFull] = try await IntentAPI.authorized { client in
                try await client.send(Paths.api.alerts.vin(vin).get).value
            }
            await notifyNew(alerts)
            let car = try await IntentAPI.car()
            await CommandNotifier.shared.update(car)
            WidgetCenter.shared.reloadAllTimelines()
            return true
        } catch {
            return false
        }
    }

    @MainActor
    private static func notifyNew(_ alerts: [AlertHistoryFull]) {
        let seen = UserDefaults.standard.integer(forKey: seenKey)
        // The first run only takes note of what is there, so old alerts don't all pop up at once
        if seen > 0 {
            for alert in alerts.filter({ ($0.id ?? 0) > seen }).sorted(by: { ($0.id ?? 0) < ($1.id ?? 0) }).suffix(3) {
                CommandNotifier.shared.post(alert)
            }
        }
        markSeen(alerts)
    }

    // Alerts the user has already seen in the app
    static func markSeen(_ alerts: [AlertHistoryFull]) {
        let newest = alerts.compactMap(\.id).max() ?? 0
        if newest > UserDefaults.standard.integer(forKey: seenKey) {
            UserDefaults.standard.set(newest, forKey: seenKey)
        }
    }
}
