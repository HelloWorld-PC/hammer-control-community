import SwiftUI

enum Format {
    static func relative(_ timestamp: Int?) -> String {
        guard let timestamp else {
            return "Never"
        }

        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        return RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
    }

    static func count(_ value: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(value) \(value == 1 ? singular : (plural ?? singular + "s"))"
    }

    static func outcomeLabel(_ outcome: String) -> String {
        outcome
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }

    static func outcomeColor(_ outcome: String) -> Color {
        switch outcome.lowercased() {
        case "installed", "success", "ok", "updated":
            return .green
        case "failed", "error":
            return .red
        case "deferred", "skipped", "partial":
            return .orange
        default:
            return .secondary
        }
    }
}
