//
//  AppLock.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 26.11.2026.
//

import Foundation
import SwiftUI
import UIKit
import LocalAuthentication
import CryptoKit
import KeychainAccess

@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()

    static let pinLength = 4
    // A quick trip to another app doesn't ask again
    private let graceSeconds: TimeInterval = 60
    private let maxAttempts = 5
    private let waitSeconds: TimeInterval = 30

    private let pinKey = "ocw_app_lock_pin"
    @AppStorage("app_lock_biometrics") var useBiometrics = false {
        willSet { objectWillChange.send() }
    }

    @Published private(set) var isLocked: Bool { didSet { updateWindow() } }
    // Covers the screen in the app switcher
    @Published private(set) var isHidden = false { didSet { updateWindow() } }
    @Published private(set) var lockedUntil: Date? = nil
    private var failures = 0
    private var backgroundedAt: Date? = nil
    // Its own window, so it also covers sheets that are open
    private var window: UIWindow? = nil

    var isEnabled: Bool { storedHash != nil }

    private init() {
        isLocked = (try? KeychainConfig.keychain().get(pinKey)) != nil
    }

    var biometryName: String? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return nil
        }
    }

    // MARK: PIN

    private var storedHash: String? { try? KeychainConfig.keychain().get(pinKey) }

    // Salt:sha256(salt + pin)
    private func hash(_ pin: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data((salt + pin).utf8))
        return salt + ":" + digest.map { String(format: "%02x", $0) }.joined()
    }

    func setPin(_ pin: String) {
        try? KeychainConfig.keychain().set(hash(pin, salt: UUID().uuidString), key: pinKey)
        objectWillChange.send()
    }

    func disable() {
        try? KeychainConfig.keychain().remove(pinKey)
        useBiometrics = false
        isLocked = false
        objectWillChange.send()
    }

    // False also while waiting after too many wrong tries
    func unlock(pin: String) -> Bool {
        if let lockedUntil, lockedUntil > Date() { return false }
        guard let stored = storedHash, let salt = stored.split(separator: ":").first else { return false }
        if hash(pin, salt: String(salt)) == stored {
            unlocked()
            return true
        }
        failures += 1
        if failures >= maxAttempts {
            failures = 0
            lockedUntil = Date().addingTimeInterval(waitSeconds)
        }
        return false
    }

    func unlockWithBiometrics() async {
        guard useBiometrics, isLocked, biometryName != nil else { return }
        let ok = (try? await LAContext().evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                                        localizedReason: NSLocalizedString("Unlock the app", comment: ""))) ?? false
        if ok { unlocked() }
    }

    // A forgotten PIN can be removed with the iPhone's own passcode
    func resetWithDevicePasscode() async {
        let ok = (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication,
                                                        localizedReason: NSLocalizedString("Remove the app PIN", comment: ""))) ?? false
        if ok { disable() }
    }

    private func unlocked() {
        failures = 0
        lockedUntil = nil
        withAnimation(.easeOut(duration: 0.25)) { isLocked = false }
    }

    // MARK: Scene

    func scenePhaseChanged(_ phase: ScenePhase) {
        guard isEnabled else {
            isHidden = false
            return
        }
        switch phase {
        case .active:
            isHidden = false
            if let at = backgroundedAt, Date().timeIntervalSince(at) > graceSeconds { isLocked = true }
            backgroundedAt = nil
        case .inactive:
            isHidden = true
        case .background:
            isHidden = true
            if backgroundedAt == nil { backgroundedAt = Date() }
        @unknown default:
            break
        }
        updateWindow()
    }

    private func updateWindow() {
        let show = isEnabled && (isLocked || isHidden)
        if show, window == nil {
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
            let host = UIHostingController(rootView: AppLockOverlay(lock: self)
                .preferredColorScheme(.dark)
                .environment(\.locale, AppLanguage.current.locale))
            host.view.backgroundColor = .clear
            let w = UIWindow(windowScene: scene)
            w.windowLevel = .alert + 1
            w.rootViewController = host
            w.makeKeyAndVisible()
            window = w
        } else if !show, let w = window {
            w.isHidden = true
            window = nil
            w.windowScene?.windows.first { $0 !== w && !$0.isHidden }?.makeKey()
        }
    }
}
