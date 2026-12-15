import Foundation

public enum StartupScope: String, Sendable, CaseIterable, Hashable {
    case userAgent
    case systemAgent
    case systemDaemon
    case appleAgent
    case appleDaemon

    public var title: String {
        switch self {
        case .userAgent:
            return "User agents"
        case .systemAgent:
            return "System agents"
        case .systemDaemon:
            return "System daemons"
        case .appleAgent:
            return "Apple agents"
        case .appleDaemon:
            return "Apple daemons"
        }
    }

    public var isApple: Bool {
        self == .appleAgent || self == .appleDaemon
    }

    public var isUserLevel: Bool {
        self == .userAgent
    }
}

public struct StartupItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let label: String
    public let scope: StartupScope
    public let program: String?
    public let plistURL: URL
    public let isEnabled: Bool
    public let runAtLoad: Bool
    public let keepAlive: Bool

    public init(
        id: String,
        label: String,
        scope: StartupScope,
        program: String?,
        plistURL: URL,
        isEnabled: Bool,
        runAtLoad: Bool,
        keepAlive: Bool
    ) {
        self.id = id
        self.label = label
        self.scope = scope
        self.program = program
        self.plistURL = plistURL
        self.isEnabled = isEnabled
        self.runAtLoad = runAtLoad
        self.keepAlive = keepAlive
    }
}

public struct StartupItemsReader: Sendable {
    private let roots: [(URL, StartupScope)]
    private let disabledLabels: Set<String>?

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        disabledLabels: Set<String>? = nil,
        roots: [(URL, StartupScope)]? = nil
    ) {
        let standardizedHome = home.standardizedFileURL

        self.roots = roots ?? [
            (standardizedHome.appendingPathComponent("Library/LaunchAgents"), .userAgent),
            (URL(fileURLWithPath: "/Library/LaunchAgents"), .systemAgent),
            (URL(fileURLWithPath: "/Library/LaunchDaemons"), .systemDaemon),
            (URL(fileURLWithPath: "/System/Library/LaunchAgents"), .appleAgent),
            (URL(fileURLWithPath: "/System/Library/LaunchDaemons"), .appleDaemon),
        ]
        self.disabledLabels = disabledLabels
    }

    public func items() -> [StartupItem] {
        let disabled = disabledLabels ?? Self.readDisabledLabels()
        var items: [StartupItem] = []

        for (root, scope) in roots {
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for child in children where child.pathExtension == "plist" {
                guard let item = parse(child, scope: scope, disabled: disabled) else {
                    continue
                }

                items.append(item)
            }
        }

        return items.sorted {
            if $0.scope != $1.scope {
                return scopeOrder($0.scope) < scopeOrder($1.scope)
            }

            return $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending
        }
    }

    public static func parseDisabled(_ output: String) -> Set<String> {
        var labels: Set<String> = []

        for line in output.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            guard trimmed.contains("=> true") else {
                continue
            }

            guard
                let firstQuote = trimmed.firstIndex(of: "\""),
                let lastQuote = trimmed.lastIndex(of: "\""),
                firstQuote < lastQuote
            else {
                continue
            }

            labels.insert(String(trimmed[trimmed.index(after: firstQuote)..<lastQuote]))
        }

        return labels
    }

    private func parse(
        _ url: URL,
        scope: StartupScope,
        disabled: Set<String>
    ) -> StartupItem? {
        guard
            let data = try? Data(contentsOf: url),
            let values = try? PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
            ) as? [String: Any]
        else {
            return nil
        }

        let label = values["Label"] as? String
            ?? url.deletingPathExtension().lastPathComponent
        let program = values["Program"] as? String
            ?? (values["ProgramArguments"] as? [String])?.first
        let runAtLoad = values["RunAtLoad"] as? Bool ?? false
        let keepAlive: Bool

        if let value = values["KeepAlive"] as? Bool {
            keepAlive = value
        } else {
            keepAlive = values["KeepAlive"] != nil
        }

        let plistDisabled = values["Disabled"] as? Bool ?? false

        return StartupItem(
            id: url.path,
            label: label,
            scope: scope,
            program: program,
            plistURL: url,
            isEnabled: !disabled.contains(label) && !plistDisabled,
            runAtLoad: runAtLoad,
            keepAlive: keepAlive
        )
    }

    private static func readDisabledLabels() -> Set<String> {
        var labels: Set<String> = []
        labels.formUnion(runLaunchctl(["print-disabled", "user/\(getuid())"]))
        labels.formUnion(runLaunchctl(["print-disabled", "system"]))
        return labels
    }

    private static func runLaunchctl(_ arguments: [String]) -> Set<String> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return []
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard let output = String(data: data, encoding: .utf8) else {
            return []
        }

        return parseDisabled(output)
    }

    private func scopeOrder(_ scope: StartupScope) -> Int {
        switch scope {
        case .userAgent:
            return 0
        case .systemAgent:
            return 1
        case .systemDaemon:
            return 2
        case .appleAgent:
            return 3
        case .appleDaemon:
            return 4
        }
    }
}

public struct StartupItemsController: Sendable {
    public init() {}

    public func setEnabled(_ item: StartupItem, enabled: Bool) -> Bool {
        guard item.scope.isUserLevel else {
            return false
        }

        let domain = "gui/\(getuid())/\(item.label)"

        return run([enabled ? "enable" : "disable", domain])
    }

    private func run(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return false
        }

        process.waitUntilExit()

        return process.terminationStatus == 0
    }
}
