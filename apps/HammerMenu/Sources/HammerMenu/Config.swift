import Foundation

enum Config {
    static var supportDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/hammer-control")
    }

    static var logsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/hammer-control")
    }

    static var reportConfigURL: URL {
        supportDirectory.appendingPathComponent("report.env")
    }

    static var patchEngineBinary: String {
        values["PATCH_ENGINE_BIN"] ?? "/usr/local/bin/patch-engine"
    }

    static var hammerURL: URL? {
        if let raw = values["HAMMER_URL"], !raw.isEmpty, let url = URL(string: raw) {
            return url
        }

        return URL(string: "https://app.hammercontrol.com")
    }

    /// Rewrites report.env, keeping every key the app does not manage.
    static func update(_ updates: [String: String]) {
        var current = values

        for (key, value) in updates {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.isEmpty {
                current.removeValue(forKey: key)
            } else {
                current[key] = trimmed
            }
        }

        let text = current
            .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "\n")

        try? FileManager.default.createDirectory(
            at: supportDirectory,
            withIntermediateDirectories: true
        )
        try? (text + "\n").write(to: reportConfigURL, atomically: true, encoding: .utf8)
    }

    static var values: [String: String] {
        guard let text = try? String(contentsOf: reportConfigURL, encoding: .utf8) else {
            return [:]
        }

        return parse(text)
    }

    static func parse(_ text: String) -> [String: String] {
        var values: [String: String] = [:]

        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }

            guard let separator = trimmed.firstIndex(of: "=") else {
                continue
            }

            let key = String(trimmed[..<separator]).trimmingCharacters(in: .whitespaces)
            var value = String(trimmed[trimmed.index(after: separator)...])
                .trimmingCharacters(in: .whitespaces)

            if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
                value.removeFirst()
                value.removeLast()
            }

            if !key.isEmpty {
                values[key] = value
            }
        }

        return values
    }
}
