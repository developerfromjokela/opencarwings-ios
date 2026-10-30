//
//  NoDataView.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 26.10.2026.
//

import SwiftUI
import RestAPI

enum DataWarning {
    case connectionSettings(learnMore: URL?)
    case privacyScreen

    var message: LocalizedStringKey {
        switch self {
        case .connectionSettings:
            return LocalizedStringKey("In order to receive data, CARWINGS navigation unit must have correct connection settings.")
        case .privacyScreen:
            return LocalizedStringKey("In order to receive vehicle data, you have to accept privacy screen on navigation startup. However, depending on TCU data collection settings, all information may not be transmitted.")
        }
    }

    var learnMoreURL: URL? {
        if case .connectionSettings(let url) = self { return url }
        return nil
    }

    static func `for`(_ car: Car?, baseUrl: String) -> DataWarning? {
        guard let car else { return nil }
        switch car.tcuType {
        case .continental2012:
            return .connectionSettings(learnMore: URL(string: baseUrl+"/static/navi_guide.html"))
        default:
            return .privacyScreen
        }
    }
}

// MARK: - Reusable empty view

struct NoDataView: View {
    let title: LocalizedStringKey
    var message: LocalizedStringKey? = nil
    var warning: DataWarning? = nil

    init(_ title: LocalizedStringKey,
         message: LocalizedStringKey? = nil,
         warning: DataWarning? = nil) {
        self.title = title
        self.message = message
        self.warning = warning
    }

    var body: some View {
        VStack(alignment: .center, spacing: 16) {
            Text(title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)

            if let message {
                Text(message)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if let warning {
                DataWarningHolder(warning: warning)
            }
        }
        .frame(maxWidth: 420)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

private struct DataWarningHolder: View {
    let warning: DataWarning

    var body: some View {
        VStack(spacing: 8) {
            Label {
                Text(warning.message)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .font(.subheadline)
            .foregroundStyle(.orange)
            .multilineTextAlignment(.leading)

            if let url = warning.learnMoreURL {
                Link("Learn more", destination: url)
                    .font(.subheadline.weight(.medium))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}
