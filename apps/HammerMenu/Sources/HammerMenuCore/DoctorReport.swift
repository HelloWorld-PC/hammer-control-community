import Foundation

public struct DoctorSummary: Codable, Sendable {
    public let ok: Int
    public let warn: Int
    public let fail: Int
}

public struct DoctorCheck: Codable, Identifiable, Sendable {
    public let name: String
    public let status: String
    public let detail: String

    public var id: String { name }
}

public struct DoctorReport: Codable, Sendable {
    public let engineVersion: String
    public let checks: [DoctorCheck]
    public let summary: DoctorSummary

    enum CodingKeys: String, CodingKey {
        case engineVersion = "engine_version"
        case checks
        case summary
    }
}

public enum VersionComparator {
    /// Compares dotted numeric versions such as `0.2.5` and `v0.2.6`.
    public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = components(lhs)
        let right = components(rhs)
        let count = max(left.count, right.count)

        for index in 0..<count {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0

            if a < b {
                return .orderedAscending
            }

            if a > b {
                return .orderedDescending
            }
        }

        return .orderedSame
    }

    private static func components(_ value: String) -> [Int] {
        value
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            .split(separator: ".")
            .map { part in
                Int(part.prefix { $0.isNumber }) ?? 0
            }
    }
}
