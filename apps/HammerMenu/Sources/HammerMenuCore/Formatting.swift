import Foundation

public enum Format {
    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = .current
        formatter.dateFormat = "d MMM yyyy, HH:mm zzz"
        return formatter
    }()

    /// A stable, human timestamp such as `15 Dec 2026, 09:36 EET`.
    public static func timestamp(_ date: Date) -> String {
        timestampFormatter.string(from: date)
    }

    public static func timestamp(epoch: Int?) -> String {
        guard let epoch else {
            return "Never"
        }

        return timestamp(Date(timeIntervalSince1970: TimeInterval(epoch)))
    }

    public static func timestamp(iso: String?) -> String {
        guard let iso, !iso.isEmpty else {
            return "Not recorded"
        }

        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        if let date = parser.date(from: iso) {
            return timestamp(date)
        }

        parser.formatOptions = [.withInternetDateTime]

        if let date = parser.date(from: iso) {
            return timestamp(date)
        }

        return iso
    }

    public static func relative(_ timestamp: Int?, now: Date = Date()) -> String {
        guard let timestamp else {
            return "Never"
        }

        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full

        return formatter.localizedString(for: date, relativeTo: now)
    }

    public static func count(_ value: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(value) \(value == 1 ? singular : (plural ?? singular + "s"))"
    }

    public static func outcomeLabel(_ outcome: String) -> String {
        switch outcome.lowercased() {
        case "installed", "updated", "success", "ok":
            return "Installed"
        case "partial":
            return "Partly installed"
        case "deferred", "skipped":
            return "Deferred"
        case "failed", "error":
            return "Failed"
        case "no_updates", "nothing_to_do":
            return "No updates"
        default:
            return outcome
                .replacingOccurrences(of: "_", with: " ")
                .capitalized
        }
    }

    public static func version(_ value: String?) -> String {
        guard let value, !value.isEmpty else {
            return "Unknown"
        }

        return value
    }

    public static func shortDigest(_ digest: String?) -> String {
        guard let digest, !digest.isEmpty else {
            return "Not recorded"
        }

        let value = digest.replacingOccurrences(of: "sha256:", with: "")

        if value.count <= 12 {
            return value
        }

        return String(value.prefix(12)) + "…"
    }

    public static func bytes(_ value: Int64) -> String {
        guard value > 0 else {
            return "0 MB"
        }

        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        formatter.includesUnit = true
        formatter.isAdaptive = true

        return formatter.string(fromByteCount: value)
    }

    public static func elapsed(since start: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        let minutes = seconds / 60

        if minutes < 1 {
            return "\(seconds)s"
        }

        if minutes < 60 {
            return "\(minutes)m \(seconds % 60)s"
        }

        return "\(minutes / 60)h \(minutes % 60)m"
    }
}
