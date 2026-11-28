//
//  NoticeView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 24.11.2026.
//

import SwiftUI

/// Full-screen notice that stays until the user taps OK.
struct NoticeOverlay: View {
    @ObservedObject var center: NoticeCenter

    var body: some View {
        ZStack {
            if let notice = center.current {
                Color.black.opacity(0.7)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {}
                NoticeCard(notice: notice) {
                    Haptics.success()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        center.confirm(notice)
                    }
                }
                .padding(.horizontal, 20)
                .transition(.scale(scale: 0.94).combined(with: .opacity))
                .id(notice.id)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: center.current)
    }
}

/// Small round button on the home screen while a notice is active, so it can be read again after OK.
/// It takes the colour of the most serious notice and pulses, faster the more serious it is.
struct NoticeButton: View {
    @EnvironmentObject private var center: NoticeCenter

    var body: some View {
        ZStack {
            if let notice = center.active.first, center.current == nil {
                Button {
                    Haptics.tap()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        center.reopen()
                    }
                } label: {
                    NoticeBadge(notice: notice, count: center.active.count)
                }
                .buttonStyle(ModernPressStyle())
                .accessibilityLabel(Text("Show service notice"))
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: center.active.isEmpty || center.current != nil)
    }
}

private struct NoticeBadge: View {
    let notice: ServiceNotice
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    private var tint: Color { notice.level.tint }

    private var period: Double {
        switch notice.level {
        case .critical: return 0.9
        case .high: return 1.3
        case .medium: return 1.9
        case .low: return 2.6
        }
    }

    var body: some View {
        Image(systemName: notice.kind.icon)
            .font(.system(size: 15, weight: .regular))
            .foregroundStyle(tint)
            .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion && notice.level == .critical)
            .frame(width: 36, height: 36)
            .background(Circle().fill(ModernTheme.surfaceRaised))
            .overlay(Circle().stroke(tint.opacity(0.55), lineWidth: 1))
            .background {
                // A ring that grows and fades out, over and over
                Circle()
                    .stroke(tint, lineWidth: 2)
                    .scaleEffect(pulsing ? 1.7 : 1)
                    .opacity(pulsing ? 0 : 0.6)
            }
            .overlay(alignment: .topTrailing) {
                if count > 1 {
                    Text(verbatim: String(count))
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(Circle().fill(tint))
                        .offset(x: 4, y: -4)
                }
            }
            .onAppear(perform: start)
            .onChange(of: reduceMotion) { _, _ in start() }
            .onChange(of: notice.level) { _, _ in
                pulsing = false
                start()
            }
    }

    private func start() {
        guard !reduceMotion else {
            pulsing = false
            return
        }
        withAnimation(.easeOut(duration: period).repeatForever(autoreverses: false)) {
            pulsing = true
        }
    }
}

extension ServiceNotice.Severity {
    var tint: Color {
        switch self {
        case .low: return ModernTheme.active
        case .medium: return ModernTheme.statusWarning
        case .high: return ModernTheme.statusSerious
        case .critical: return ModernTheme.statusCritical
        }
    }
}

extension ServiceNotice.Kind {
    var icon: String {
        switch self {
        case .maintenance: return "wrench.and.screwdriver"
        case .outage: return "exclamationmark.triangle"
        case .info: return "info.circle"
        }
    }
}

private struct NoticeCard: View {
    let notice: ServiceNotice
    let onConfirm: () -> Void

    private var tint: Color { notice.level.tint }
    private var icon: String { notice.kind.icon }

    private var kindLabel: LocalizedStringKey {
        switch notice.kind {
        case .maintenance: return "Planned maintenance"
        case .outage: return "Service outage"
        case .info: return "Information"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(tint)
                Text(kindLabel)
                    .font(.footnote.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(0.8)
                    .foregroundStyle(tint)
            }

            Text(notice.localizedTitle)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            if notice.windowStart != nil || notice.windowEnd != nil {
                VStack(spacing: 0) {
                    if let start = notice.windowStart {
                        windowRow("Starts", start)
                    }
                    if notice.windowStart != nil && notice.windowEnd != nil {
                        Rectangle().fill(ModernTheme.hairline).frame(height: 1)
                    }
                    if let end = notice.windowEnd {
                        windowRow("Ends", end)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(ModernTheme.surfaceRaised)
                )
            }

            ViewThatFits(in: .vertical) {
                bodyText
                ScrollView { bodyText }
                    .frame(maxHeight: 320)
            }

            Button(action: onConfirm) {
                Text("OK")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(ModernTheme.active)
                    )
                    .foregroundStyle(.white)
            }
            .buttonStyle(ModernPressStyle())
        }
        .padding(22)
        .frame(maxWidth: 520)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(ModernTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(notice.level == .high || notice.level == .critical ? tint.opacity(0.7) : ModernTheme.hairline,
                        lineWidth: notice.level == .critical ? 2 : 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var bodyText: some View {
        Text(notice.localizedBody)
            .font(.body)
            .foregroundStyle(ModernTheme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func windowRow(_ label: LocalizedStringKey, _ date: Date) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(ModernTheme.secondary)
            Spacer()
            Text(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute().locale(AppLanguage.current.locale)))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}
