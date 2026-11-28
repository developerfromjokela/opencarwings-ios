//
//  UIStyle.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 28.11.2026.
//

import Foundation
import SwiftUI

enum UIStyle: String, CaseIterable, Identifiable {
    case classic
    case modern

    static let storageKey = "ui_style"

    /// The look a fresh install starts with, from `DefaultUIStyle` in Info.plist (classic when missing).
    static var defaultStyle: UIStyle {
        (Bundle.main.object(forInfoDictionaryKey: "DefaultUIStyle") as? String).flatMap(UIStyle.init) ?? .classic
    }

    var id: String { rawValue }

    var name: LocalizedStringKey {
        switch self {
        case .classic: return "Classic"
        case .modern: return "Modern"
        }
    }
}
