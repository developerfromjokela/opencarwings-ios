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
                    Image(systemName: notice.kind.icon)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(notice.kind.tint)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(TeslaTheme.surfaceRaised))
                        .overlay(Circle().stroke(notice.kind.tint.opacity(0.45), lineWidth: 1))
                        .overlay(alignment: .topTrailing) {
                            if center.active.count > 1 {
                                Text(verbatim: String(center.active.count))
                                    .font(.caption2.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .frame(minWidth: 16, minHeight: 16)
                                    .background(Circle().fill(notice.kind.tint))
                                    .offset(x: 4, y: -4)
                            }
                        }
                }
                .buttonStyle(TeslaPressStyle())
                .accessibilityLabel(Text("Show service notice"))
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: center.active.isEmpty || center.current != nil)
    }
}

extension ServiceNotice.Kind {
    var tint: Color {
        switch self {
        case .maintenance: return TeslaTheme.statusWarning
        case .outage: return TeslaTheme.warning
        case .info: return TeslaTheme.active
        }
    }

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

    private var tint: Color { notice.kind.tint }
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
                        Rectangle().fill(TeslaTheme.hairline).frame(height: 1)
                    }
                    if let end = notice.windowEnd {
                        windowRow("Ends", end)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(TeslaTheme.surfaceRaised)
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
                            .fill(TeslaTheme.active)
                    )
                    .foregroundStyle(.white)
            }
            .buttonStyle(TeslaPressStyle())
        }
        .padding(22)
        .frame(maxWidth: 520)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(TeslaTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(TeslaTheme.hairline, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var bodyText: some View {
        Text(notice.localizedBody)
            .font(.body)
            .foregroundStyle(TeslaTheme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func windowRow(_ label: LocalizedStringKey, _ date: Date) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(TeslaTheme.secondary)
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
