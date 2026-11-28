//
//  AppLockView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 26.11.2026.
//

import SwiftUI

struct AppLockOverlay: View {
    @ObservedObject var lock: AppLock

    var body: some View {
        if lock.isLocked {
            AppLockView(lock: lock)
                .transition(.opacity)
        } else if lock.isHidden {
            ZStack {
                ModernTheme.background.ignoresSafeArea()
                Image(systemName: "car.side")
                    .font(.system(size: 44, weight: .ultraLight))
                    .foregroundStyle(ModernTheme.tertiary)
            }
        }
    }
}

private struct AppLockView: View {
    @ObservedObject var lock: AppLock
    @State private var pin = ""
    @State private var wrong = false
    @State private var shake = 0.0
    @State private var now = Date()

    private var waiting: Int? {
        guard let until = lock.lockedUntil, until > now else { return nil }
        return Int(until.timeIntervalSince(now).rounded(.up))
    }

    var body: some View {
        ZStack {
            ModernTheme.background.ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer()
                Image(systemName: "lock.fill")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(ModernTheme.secondary)
                Text("Enter PIN")
                    .font(.title3.weight(.medium))

                HStack(spacing: 18) {
                    ForEach(0..<AppLock.pinLength, id: \.self) { i in
                        Circle()
                            .fill(i < pin.count ? Color.white : .clear)
                            .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1.2))
                            .frame(width: 14, height: 14)
                    }
                }
                .modifier(Shake(amount: shake))

                Group {
                    if let waiting {
                        Text(String(format: NSLocalizedString("Too many tries. Wait %d seconds.", comment: ""), waiting))
                    } else if wrong {
                        Text("Wrong PIN")
                    } else {
                        Text(" ")
                    }
                }
                .font(.footnote)
                .foregroundStyle(ModernTheme.warning)

                PinPad(biometryIcon: lock.useBiometrics ? biometryIcon : nil,
                       onDigit: add, onDelete: { if !pin.isEmpty { pin.removeLast() } },
                       onBiometrics: { Task { await lock.unlockWithBiometrics() } })
                    .disabled(waiting != nil)
                    .opacity(waiting != nil ? 0.4 : 1)

                Spacer()
                Button("Forgot PIN?") {
                    Task { await lock.resetWithDevicePasscode() }
                }
                .font(.footnote)
                .foregroundStyle(ModernTheme.secondary)
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 32)
        }
        .task { await lock.unlockWithBiometrics() }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { now = $0 }
    }

    private var biometryIcon: String? {
        switch lock.biometryName {
        case "Face ID": return "faceid"
        case "Touch ID": return "touchid"
        case "Optic ID": return "opticid"
        default: return nil
        }
    }

    private func add(_ digit: Int) {
        guard pin.count < AppLock.pinLength else { return }
        wrong = false
        pin.append(String(digit))
        guard pin.count == AppLock.pinLength else { return }
        if !lock.unlock(pin: pin) {
            Haptics.warning()
            wrong = lock.lockedUntil == nil
            withAnimation(.linear(duration: 0.35)) { shake += 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { pin = "" }
        }
    }
}

struct PinPad: View {
    var biometryIcon: String? = nil
    var onDigit: (Int) -> Void
    var onDelete: () -> Void
    var onBiometrics: () -> Void = {}

    private let rows = [[1, 2, 3], [4, 5, 6], [7, 8, 9]]

    var body: some View {
        VStack(spacing: 16) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 24) {
                    ForEach(row, id: \.self) { key($0) }
                }
            }
            HStack(spacing: 24) {
                if let biometryIcon {
                    circleButton(Image(systemName: biometryIcon).font(.system(size: 26, weight: .light)), filled: false, action: onBiometrics)
                } else {
                    Color.clear.frame(width: 72, height: 72)
                }
                key(0)
                circleButton(Image(systemName: "delete.left").font(.system(size: 22, weight: .light)), filled: false, action: onDelete)
            }
        }
    }

    private func key(_ n: Int) -> some View {
        circleButton(Text("\(n)").font(.system(size: 30, weight: .light, design: .rounded)), filled: true) { onDigit(n) }
    }

    private func circleButton<Label: View>(_ label: Label, filled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            label
                .frame(width: 72, height: 72)
                .background(Circle().fill(filled ? ModernTheme.surface : .clear))
        }
        .buttonStyle(ModernPressStyle())
        .foregroundStyle(.white)
    }
}

private struct Shake: GeometryEffect {
    var amount: Double
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(amount * .pi * 4), y: 0))
    }
}
