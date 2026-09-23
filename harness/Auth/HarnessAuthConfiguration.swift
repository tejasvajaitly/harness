import Foundation
import StytchCore

enum HarnessAuthConfiguration {
    static let sessionDurationMinutesValue: UInt = 525_600
    static let sessionDurationMinutes = Minutes(rawValue: sessionDurationMinutesValue)

    static var stytchPublicToken: String? {
        sanitizedBundleValue(for: "StytchPublicToken")
    }

    private static func sanitizedBundleValue(for key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("$("), !trimmed.contains("..."), !trimmed.contains("__") else {
            return nil
        }
        return trimmed
    }
}
