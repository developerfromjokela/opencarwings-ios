//
//  AppLockSettingsView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 26.11.2026.
//

import SwiftUI

struct AppLockSettingsView: View {
    @ObservedObject var lock = AppLock.shared
    @State private var choosingPin = false

    private var enabled: Binding<Bool> {
        Binding(get: { lock.isEnabled }, set: { on in
            if on { choosingPin = true } else { lock.disable() }
        })
    }

    var body: some View {
        List {
            Section {
                Toggle("Lock the app with a PIN", isOn: enabled)
                if lock.isEnabled, let name = lock.biometryName {
                    Toggle(String(format: NSLocalizedString("Unlock with %@", comment: "Face ID or Touch ID"), name),
                           isOn: $lock.useBiometrics)
                }
                if lock.isEnabled {
                    Button("Change PIN") { choosingPin = true }
                }
            } footer: {
                Text("The app asks for the PIN when it opens, and when it has been in the background for more than a minute. If you forget the PIN, you can remove it on the lock screen with the iPhone's passcode.")
            }
        }
        .navigationTitle(Text("App lock"))
        .sheet(isPresented: $choosingPin) {
            ChoosePinView { pin in
                lock.setPin(pin)
                if lock.biometryName != nil && !lock.useBiometrics { lock.useBiometrics = true }
                choosingPin = false
            }
            .presentationDetents([.large])
        }
    }
}

private struct ChoosePinView: View {
    var onDone: (String) -> Void
    @State private var first: String? = nil
    @State private var pin = ""
    @State private var mismatch = false

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            Text(first == nil ? LocalizedStringKey("Choose a 4-digit PIN") : LocalizedStringKey("Enter the PIN again"))
                .font(.title3.weight(.medium))
            HStack(spacing: 18) {
                ForEach(0..<AppLock.pinLength, id: \.self) { i in
                    Circle()
                        .fill(i < pin.count ? Color.white : .clear)
                        .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1.2))
                        .frame(width: 14, height: 14)
                }
            }
            Text(mismatch ? LocalizedStringKey("The PINs didn't match. Try again.") : LocalizedStringKey(" "))
                .font(.footnote)
                .foregroundStyle(ModernTheme.warning)
            PinPad(onDigit: add, onDelete: { if !pin.isEmpty { pin.removeLast() } })
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(ModernTheme.background.ignoresSafeArea())
    }

    private func add(_ digit: Int) {
        guard pin.count < AppLock.pinLength else { return }
        mismatch = false
        pin.append(String(digit))
        guard pin.count == AppLock.pinLength else { return }
        let entered = pin
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            pin = ""
            if let first {
                if first == entered {
                    Haptics.success()
                    onDone(entered)
                } else {
                    Haptics.warning()
                    mismatch = true
                    self.first = nil
                }
            } else {
                first = entered
            }
        }
    }
}
