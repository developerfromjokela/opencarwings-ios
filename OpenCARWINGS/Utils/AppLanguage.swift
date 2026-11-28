//
//  AppLanguage.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 24.11.2026.
//

import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case norwegian = "nb"
    case english = "en"

    static let storageKey = "app_language"

    var id: String { rawValue }
    var name: String { self == .norwegian ? "Norsk" : "English" }

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .norwegian
    }

    // The bundle reads AppleLanguages at launch, so this must run before any text is shown
    static func apply(_ language: AppLanguage = current) {
        UserDefaults.standard.set(language.rawValue, forKey: storageKey)
        UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
    }

    var locale: Locale {
        Locale(identifier: "\(rawValue)_\(Locale.current.region?.identifier ?? "NO")")
    }
}
