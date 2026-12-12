import AppKit
import Foundation
import HammerMenuCore
import ServiceManagement

@MainActor
final class StatusModel: ObservableObject {
    @Published var status: StatusReport?
    @Published var error: String?
    @Published var actionMessage: String?
    @Published var loading = false
    @Published var running = false
    @Published var launchAtLogin = false
    @Published var notificationsEnabled = false
    @Published var lastChecked: Date?
    @Published var runStartedAt: Date?
    @Published var enginePath = Config.patchEngineBinary
    @Published var engineAvailable = Config.isExecutable(Config.patchEngineBinary)

    private let notificationsKey = "HammerMenu.notificationsEnabled"
    private let isPreview: Bool
    private var runHandle: ProcessHandle?
    private var refreshTask: Task<Void, Never>?
    private var previousPendingCount = 0

    init(autoRefresh: Bool = true, isPreview: Bool = false) {
        self.isPreview = isPreview
        notificationsEnabled = UserDefaults.standard.bool(forKey: notificationsKey)
        refreshLaunchAtLogin()

        if autoRefresh && !isPreview {
            refresh()
        }
    }

    static func preview(status: StatusReport? = PreviewData.status) -> StatusModel {
        let model = StatusModel(autoRefresh: false, isPreview: true)
        model.status = status
        model.lastChecked = Date()
        model.engineAvailable = status != nil
        return model
    }

    var isUpToDate: Bool {
        status?.isUpToDate == true
    }

    var needsSetup: Bool {
        status == nil && !engineAvailable
    }

    var engineVersion: String? {
        status?.engineVersion
    }

    func refresh() {
        Task {
            await refreshNow()
        }
    }

    func refreshNow() async {
        guard !isPreview, !loading else {
            return
        }

        loading = true
        defer { loading = false }

        let path = Config.patchEngineBinary
        enginePath = path
        engineAvailable = Config.isExecutable(path)

        let result = await ProcessRunner.run(
            executable: path,
            arguments: ["status", "--json"],
            timeout: 12
        )

        switch result {
        case .success(let output):
            do {
                let report = try JSONDecoder().decode(
                    StatusReport.self,
                    from: Data(output.stdout.utf8)
                )

                let previous = previousPendingCount
                status = report
                error = nil
                lastChecked = Date()
                previousPendingCount = report.pendingCount

                if notificationsEnabled, report.pendingCount > previous {
                    NotificationService.shared.send(
                        title: "Updates ready",
                        body: "\(Format.count(report.pendingCount, "app")) can be updated."
                    )
                }
            } catch {
                self.error = "The engine returned status the app could not read. \(error.localizedDescription)"
            }

        case .failure(let failure):
            error = friendlyMessage(failure)
            lastChecked = Date()
        }
    }

    func runUpdate() {
        guard !isPreview, !running else {
            return
        }

        guard (status?.pendingCount ?? 0) > 0 else {
            actionMessage = "Everything is up to date."
            return
        }

        running = true
        runStartedAt = Date()
        actionMessage = nil
        error = nil

        let handle = ProcessHandle()
        runHandle = handle
        let path = Config.patchEngineBinary

        Task {
            let result = await ProcessRunner.run(
                executable: path,
                arguments: ["run"],
                timeout: nil,
                handle: handle,
                environment: Config.dialogEnvironment
            )

            running = false
            runHandle = nil
            runStartedAt = nil

            switch result {
            case .success:
                actionMessage = "Update finished. Refreshing status…"
                if notificationsEnabled {
                    NotificationService.shared.send(
                        title: "Update finished",
                        body: "Hammer Control finished the run."
                    )
                }
            case .failure(let failure):
                if case .cancelled = failure {
                    actionMessage = "Update cancelled."
                } else {
                    error = failure.message
                    if notificationsEnabled {
                        NotificationService.shared.send(
                            title: "Update failed",
                            body: failure.message
                        )
                    }
                }
            }

            refresh()
        }
    }

    func cancelRun() {
        runHandle?.cancel()
        actionMessage = "Cancelling…"
    }

    func saveSettings(enginePath: String, hammerURL: String) async -> Bool {
        let path = enginePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = hammerURL.trimmingCharacters(in: .whitespacesAndNewlines)

        guard Config.isExecutable(path) else {
            error = "Choose an executable patch-engine binary."
            return false
        }

        if !url.isEmpty {
            guard let parsed = URL(string: url), let scheme = parsed.scheme?.lowercased(),
                  scheme == "https" || (scheme == "http" && parsed.host == "localhost")
            else {
                error = "The control plane URL must use https, or http on localhost."
                return false
            }
        }

        do {
            try Config.update([
                "PATCH_ENGINE_BIN": path,
                "HAMMER_URL": url,
            ])
        } catch {
            self.error = "Could not save settings: \(error.localizedDescription)"
            return false
        }

        self.enginePath = path
        engineAvailable = true
        actionMessage = "Settings saved."
        await refreshNow()
        return true
    }

    func useEnginePath(_ path: String) async {
        self.enginePath = path
        engineAvailable = Config.isExecutable(path)
        _ = await saveSettings(enginePath: path, hammerURL: Config.hammerURL?.absoluteString ?? "")
    }

    func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }

            actionMessage = enabled
                ? "Hammer Control will open at login."
                : "Login item removed."
        } catch {
            self.error = "Login item: \(error.localizedDescription)"
        }

        refreshLaunchAtLogin()
    }

    func setNotificationsEnabled(_ enabled: Bool) async {
        if enabled {
            let granted = await NotificationService.shared.requestAuthorization()

            guard granted else {
                notificationsEnabled = false
                UserDefaults.standard.set(false, forKey: notificationsKey)
                error = "Notifications are disabled in System Settings."
                return
            }
        }

        notificationsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: notificationsKey)
    }

    func startAutoRefresh() {
        guard !isPreview, refreshTask == nil else {
            return
        }

        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))

                guard !Task.isCancelled, let self else {
                    break
                }

                await self.refreshNow()
            }
        }
    }

    func stopAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    func openHammerControl() {
        if let url = Config.hammerURL {
            NSWorkspace.shared.open(url)
        } else {
            error = "HAMMER_URL is not configured."
        }
    }

    func openLogs() {
        try? FileManager.default.createDirectory(
            at: Config.logsDirectory,
            withIntermediateDirectories: true
        )
        NSWorkspace.shared.open(Config.logsDirectory)
    }

    func openConfigFile() {
        NSWorkspace.shared.activateFileViewerSelecting([Config.reportConfigURL])
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func copyDiagnostics() {
        var lines = [
            "\(Brand.name) \(Brand.version) (\(Brand.build))",
            "Engine: \(Config.patchEngineBinary)",
            "Control plane: \(Config.hammerURL?.absoluteString ?? "not set")",
            "Config: \(Config.reportConfigURL.path)",
            "Last checked: \(lastChecked.map { ISO8601DateFormatter().string(from: $0) } ?? "never")",
        ]

        if let status {
            lines.append("Engine version: \(status.engineVersion)")
            lines.append("Pending: \(status.pendingCount)")
            lines.append("Deferrals left: \(status.deferralsLeft)")
            lines.append("Last run: \(status.lastRun.map(String.init) ?? "never")")
            lines.append("Last error: \(status.lastError ?? "none")")

            if let catalog = status.catalog {
                lines.append("Catalog: \(catalog.source)")
                lines.append("Catalog digest: \(catalog.digest)")
            }
        }

        if let error {
            lines.append("App error: \(error)")
        }

        if let status, let json = try? JSONEncoder().encode(status),
           let text = String(data: json, encoding: .utf8)
        {
            lines.append("")
            lines.append("Status JSON:")
            lines.append(text)
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(lines.joined(separator: "\n"), forType: .string)
        actionMessage = "Diagnostics copied."
    }

    func quit() {
        NSApp.terminate(nil)
    }

    private func friendlyMessage(_ failure: ProcessRunnerError) -> String {
        switch failure {
        case .cannotRun:
            return "patch-engine was not found at \(Config.patchEngineBinary). Choose the binary in Settings."
        default:
            return failure.message
        }
    }
}
