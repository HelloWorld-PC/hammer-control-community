import Foundation

enum DeferPeriod: String, CaseIterable, Identifiable {
    case hour = "1h"
    case fourHours = "4h"
    case tomorrow = "tomorrow"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hour: return "1 hour"
        case .fourHours: return "4 hours"
        case .tomorrow: return "Tomorrow"
        }
    }
}
