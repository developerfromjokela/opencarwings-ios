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

private struct NoticeCard: View {
    let notice: ServiceNotice
    let onConfirm: () -> Void

    private var tint: Color {
        switch notice.kind {
        case .maintenance: return TeslaTheme.statusWarning
        case .outage: return TeslaTheme.warning
        case .info: return TeslaTheme.active
        }
    }

    private var icon: String {
        switch notice.kind {
        case .maintenance: return "wrench.and.screwdriver"
        case .outage: return "exclamationmark.triangle"
        case .info: return "info.circle"
        }
    }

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
