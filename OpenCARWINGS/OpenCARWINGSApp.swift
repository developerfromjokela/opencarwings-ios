//
//  OpenCARWINGSApp.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 29.4.2025.
//

import SwiftUI
import UserNotifications
import WidgetKit

@main
struct OpenCARWINGSApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var notices = NoticeCenter()
    @AppStorage(AppLanguage.storageKey) private var languageCode = AppLanguage.norwegian.rawValue
    @AppStorage(UIStyle.storageKey) private var uiStyle = UIStyle.defaultStyle.rawValue

    init() {
        AppLanguage.apply()
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView().dynamicTypeSize(.xSmall ... .accessibility1).preferredColorScheme(uiStyle == UIStyle.modern.rawValue ? .dark : nil).onAppear {
                updateWidgets()
                // onChange(of: scenePhase) doesn't fire for the first launch
                AppLock.shared.scenePhaseChanged(.active)
            }
            .overlay { NoticeOverlay(center: notices) }
            .task {
                // Notices from the status page come and go while the app is open
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                    if UIApplication.shared.applicationState == .active { await notices.refresh() }
                }
            }
            .environmentObject(notices)
            .environment(\.locale, (AppLanguage(rawValue: languageCode) ?? .norwegian).locale)
        }.onChange(of: scenePhase) { newPhase in
            AppLock.shared.scenePhaseChanged(newPhase)
            if newPhase == .active {
                updateWidgets()
                Task { await notices.refresh() }
            } else if newPhase == .background {
                BackgroundRefresh.schedule()
            }
        }
    }
    
    @Environment(\.scenePhase) private var scenePhase
        
    private func updateWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}


class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        BackgroundRefresh.register()
        // Request notification authorization
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options:[.badge, .alert, .sound]) { (granted, error) in

            // If granted comes true you can enabled features based on authorization.
            guard granted else { return }

            DispatchQueue.main.async {
              UIApplication.shared.registerForRemoteNotifications()
            }
        }
        return true
    }
    
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        print("Device Token: \(token)")
        UserDefaults.standard.set(token, forKey: "APNSToken")
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("Failed to register for remote notifications: \(error)")
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

