import Foundation

public enum Config {
    #if ENTERPRISE
        public static let editionKey = "enterprise"
        public static let editionTitle = "Enterprise"
    #else
        public static let editionKey = "community"
        public static let editionTitle = "Community"
    #endif

    public static let defaultEnginePath = "/usr/local/bin/hammer-control-\(editionKey)"

    public static let engineCandidates = [
        defaultEnginePath,
        "/usr/local/bin/hammer-control",
        "/opt/homebrew/bin/hammer-control",
        "/usr/bin/hammer-control",
    ]

    public static var supportDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Application Support/hammer-control-\(editionKey)",
                isDirectory: true
            )
    }

    public static var logsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/hammer-control-\(editionKey)", isDirectory: true)
    }

    /// Root-owned support folder used by the helper and the Dialog component.
    public static var helperSupportDirectory: String {
        "/Library/Application Support/Hammer Control \(editionTitle)"
    }

    public static var catalogKeyPath: String {
        helperSupportDirectory + "/catalog.pq.pub"
    }

    public static var helperSocketPath: String {
        "/var/run/hammer-control-\(editionKey)/helper.sock"
    }

    public static var reportConfigURL: URL {
        supportDirectory.appendingPathComponent("report.env")
    }

    public static var values: [String: String] {
        (try? String(contentsOf: reportConfigURL, encoding: .utf8)).map(parse) ?? [:]
    }

    public static var configuredEnginePath: String? {
        guard let value = values["HAMMER_CONTROL_BIN"] else {
            return nil
        }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public static var patchEngineBinary: String {
        if let configured = configuredEnginePath {
            return configured
        }

        return detectedEnginePath() ?? defaultEnginePath
    }

    public static var hammerURL: URL? {
        if let raw = values["HAMMER_URL"] {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.isEmpty {
                return URL(string: "https://app.hammercontrol.com")
            }

            return URL(string: trimmed)
        }

        return URL(string: "https://app.hammercontrol.com")
    }

    public static var dialogPath: String? {
        let bundled = helperSupportDirectory + "/Dialog.app/Contents/MacOS/Dialog"

        if isExecutable(bundled) {
            return bundled
        }

        for candidate in [
            "/usr/local/bin/dialog",
            "/Library/Application Support/Dialog/Dialog.app/Contents/MacOS/Dialog",
        ] where isExecutable(candidate) {
            return candidate
        }

        return nil
    }

    public static var dialogEnvironment: [String: String] {
        guard let dialogPath else {
            return [:]
        }

        return ["HAMMER_CONTROL_DIALOG": dialogPath]
    }

    public static func detectedEnginePath() -> String? {
        engineCandidates.first(where: isExecutable)
    }

    public static func isExecutable(_ path: String) -> Bool {
        let expanded = (path as NSString).expandingTildeInPath
        guard !expanded.isEmpty else {
            return false
        }

        return FileManager.default.isExecutableFile(atPath: expanded)
    }

    public static func ensureSupportDirectory() throws {
        try FileManager.default.createDirectory(
            at: supportDirectory,
            withIntermediateDirectories: true
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: supportDirectory.path
        )
    }

    public static func update(_ updates: [String: String]) throws {
        let existing = (try? String(contentsOf: reportConfigURL, encoding: .utf8)) ?? ""
        let text = updatedLines(existing: existing, updates: updates)

        try ensureSupportDirectory()
        try text.write(to: reportConfigURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: reportConfigURL.path
        )
    }

    public static func parse(_ text: String) -> [String: String] {
        var values: [String: String] = [:]

        for line in text.components(separatedBy: .newlines) {
            guard let pair = parseLine(line) else {
                continue
            }

            values[pair.key] = pair.value
        }

        return values
    }

    public static func updatedLines(existing: String, updates: [String: String]) -> String {
        var lines = existing.components(separatedBy: .newlines)
        var remaining = updates

        for index in lines.indices {
            guard let pair = parseLine(lines[index]) else {
                continue
            }

            guard let replacement = remaining.removeValue(forKey: pair.key) else {
                continue
            }

            let trimmed = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
            lines[index] = trimmed.isEmpty ? "" : "\(pair.key)=\(trimmed)"
        }

        let appended = remaining
            .filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { "\($0.key)=\($0.value.trimmingCharacters(in: .whitespacesAndNewlines))" }

        if !appended.isEmpty {
            if !lines.isEmpty, lines.last?.isEmpty == false {
                lines.append("")
            }

            if !lines.contains(where: { $0.trimmingCharacters(in: .whitespaces) == "# Managed by Hammer Control" }) {
                lines.append("# Managed by Hammer Control")
            }

            lines.append(contentsOf: appended)
        }

        while lines.last?.isEmpty == true {
            lines.removeLast()
        }

        return lines.joined(separator: "\n") + "\n"
    }

    private static func parseLine(_ line: String) -> (key: String, value: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        if trimmed.isEmpty || trimmed.hasPrefix("#") {
            return nil
        }

        guard let separator = trimmed.firstIndex(of: "=") else {
            return nil
        }

        let key = String(trimmed[..<separator]).trimmingCharacters(in: .whitespaces)
        var value = String(trimmed[trimmed.index(after: separator)...])
            .trimmingCharacters(in: .whitespaces)

        if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
            value.removeFirst()
            value.removeLast()
        }

        guard !key.isEmpty else {
            return nil
        }

        return (key, value)
    }
}
