//
//  CommandNotifier.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 26.11.2026.
//

import UIKit
import UserNotifications
import NotificationBannerSwift
import RestAPI

// The server's push notifications go out with the upstream app's Apple key and never reach a
// sideloaded build, so the app reports command results itself from the car updates it gets.
@MainActor
final class CommandNotifier {
    static let shared = CommandNotifier()

    private struct Pending: Codable {
        let type: Int
        let sent: Date
    }

    // Kept on disk, so a background refresh can still report a command after iOS closed the app
    private static let pendingKey = "pending_commands"
    private var pending: [String: Pending] = {
        guard let data = UserDefaults.standard.data(forKey: CommandNotifier.pendingKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Pending].self, from: data)) ?? [:]
    }() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(pending), forKey: Self.pendingKey) }
    }
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    private let giveUpAfter: TimeInterval = 30 * 60

    func sent(_ type: Int, vin: String) {
        pending[vin] = Pending(type: type, sent: Date())
        // Keeps the web socket alive for a little while if the user leaves the app right away
        if backgroundTask == .invalid {
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "command-result") {
                // iOS calls this on the main thread when the time is up
                MainActor.assumeIsolated { CommandNotifier.shared.endBackgroundTask() }
            }
        }
    }

    func update(_ car: Car) {
        guard let p = pending[car.vin] else { return }
        if Date().timeIntervalSince(p.sent) > giveUpAfter {
            finish(car.vin)
            return
        }
        guard car.isCommandRequested != true else { return }
        // Another command (a timer, another phone) has replaced ours
        if let type = car.commandType, type != p.type {
            finish(car.vin)
            return
        }
        finish(car.vin)

        let ok = car.commandResult == nil || car.commandResult == 0
        let title = ok ? Self.doneTitle(p.type)
            : String(format: NSLocalizedString("%@ did not work", comment: "A command to the car failed. %@ is the command, e.g. Lock"), Self.name(p.type))
        let detail = ok ? nil : (car.commandResultDisplay.isEmpty ? nil : car.commandResultDisplay)
        let nickname = car.nickname?.isEmpty == false ? car.nickname : nil
        show(title: title, subtitle: detail ?? nickname, ok: ok)
    }

    func clear() {
        pending = [:]
        endBackgroundTask()
    }

    // Server alerts (charging done, cable reminder…) that arrive while the app is in the background
    func alertInBackground(_ alert: AlertHistoryFull) {
        guard UIApplication.shared.applicationState != .active else { return }
        post(alert)
    }

    func post(_ alert: AlertHistoryFull) {
        post(title: alert.car?.nickname ?? alert.car?.vin ?? NSLocalizedString("Notification", comment: ""),
             body: [alert.typeDisplay, alert.additionalData].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    private func finish(_ vin: String) {
        pending[vin] = nil
        if pending.isEmpty { endBackgroundTask() }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func show(title: String, subtitle: String?, ok: Bool) {
        if UIApplication.shared.applicationState == .active {
            if ok { Haptics.success() } else { Haptics.warning() }
            let banner = GrowingNotificationBanner(title: title, subtitle: subtitle, style: ok ? .success : .danger)
            banner.show(queuePosition: .front, bannerPosition: .top)
        } else {
            post(title: title, body: subtitle ?? "")
        }
    }

    private func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    static func name(_ type: Int) -> String {
        switch type {
        case 1: return NSLocalizedString("Refresh data", comment: "")
        case 2: return NSLocalizedString("Charge start", comment: "")
        case 3: return NSLocalizedString("A/C on", comment: "")
        case 4: return NSLocalizedString("A/C off", comment: "")
        case 5: return NSLocalizedString("Read configuration", comment: "")
        case 6: return NSLocalizedString("Charging to 80%", comment: "")
        case 7: return NSLocalizedString("Unlock", comment: "")
        case 8: return NSLocalizedString("Lock", comment: "")
        case 9: return NSLocalizedString("Honk", comment: "")
        case 10: return NSLocalizedString("Flash lights", comment: "")
        case 11: return NSLocalizedString("Flash & honk", comment: "")
        case 12: return NSLocalizedString("Stop horn & lights", comment: "")
        default: return NSLocalizedString("Command", comment: "")
        }
    }

    private static func doneTitle(_ type: Int) -> String {
        switch type {
        case 1: return NSLocalizedString("The car has sent new data", comment: "Command result")
        case 2: return NSLocalizedString("Charging has started", comment: "Command result")
        case 3: return NSLocalizedString("Climate is on", comment: "Command result")
        case 4: return NSLocalizedString("Climate is off", comment: "Command result")
        case 5: return NSLocalizedString("TCU settings have been read", comment: "Command result")
        case 6: return NSLocalizedString("Charging to 80% has started", comment: "Command result")
        case 7: return NSLocalizedString("The doors are unlocked", comment: "Command result")
        case 8: return NSLocalizedString("The doors are locked", comment: "Command result")
        case 9: return NSLocalizedString("The car honked", comment: "Command result")
        case 10: return NSLocalizedString("The lights flashed", comment: "Command result")
        case 11: return NSLocalizedString("The car flashed and honked", comment: "Command result")
        case 12: return NSLocalizedString("Horn and lights stopped", comment: "Command result")
        default: return NSLocalizedString("The car has answered", comment: "Command result")
        }
    }
}
