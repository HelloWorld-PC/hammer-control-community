import AppKit
import Foundation
import ServiceManagement

@MainActor
final class StatusModel: ObservableObject {
    @Published var status: StatusReport?
    @Published var error: String?
    @Published var actionMessage: String?
    @Published var loading = false
    @Published var running = false
    @Published var launchAtLogin = false

    init() {
        refresh()
        refreshLaunchAtLogin()
    }


    func refresh() {
        guard !loading else { return }
        loading = true
        error = nil

        Task {
            let result = await Task.detached { Self.loadStatus() }.value

            switch result {
            case .success(let report):
                status = report
            case .failure(let failure):
                error = failure.message
            }

            loading = false
        }
    }

    func runUpdate() {
        guard !running else { return }
        running = true
        actionMessage = nil
        error = nil

        Task {
            let result = await Task.detached {
                ProcessRunner.run(Config.patchEngineBinary, ["run"])
            }.value

            switch result {
            case .success:
                actionMessage = "Update run finished."
            case .failure(let failure):
                error = failure.message
            }

            running = false
            refresh()
        }
    }

    func openHammerControl() {
        if let url = Config.hammerURL {
            NSWorkspace.shared.open(url)
        } else {
            error = "HAMMER_URL is not configured in report.env."
        }
    }

    func openLogs() {
        try? FileManager.default.createDirectory(
            at: Config.logsDirectory,
            withIntermediateDirectories: true
        )
        NSWorkspace.shared.open(Config.logsDirectory)
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func saveSettings(enginePath: String, hammerURL: String) {
        Config.update([
            "PATCH_ENGINE_BIN": enginePath,
            "HAMMER_URL": hammerURL,
        ])
        actionMessage = "Settings saved."
        refresh()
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

            actionMessage = enabled ? "Hammer Control will open at login." : "Login item removed."
        } catch {
            self.error = "Login item: \(error.localizedDescription)"
        }

        refreshLaunchAtLogin()
    }

    func copyDiagnostics() {
        var lines = [
            "\(Brand.name) \(Brand.version) (\(Brand.build))",
            "Engine: \(Config.patchEngineBinary)",
            "Control plane: \(Config.hammerURL?.absoluteString ?? "not set")",
        ]

        if let status {
            lines.append("Engine version: \(status.engineVersion)")
            lines.append("Pending: \(status.pendingCount)")
            lines.append("Deferrals left: \(status.deferralsLeft)")
            lines.append("Last run: \(status.lastRun.map(String.init) ?? "never")")
        }

        if let error {
            lines.append("Error: \(error)")
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(lines.joined(separator: "\n"), forType: .string)
        actionMessage = "Diagnostics copied."
    }

    func quit() {
        NSApp.terminate(nil)
    }

    nonisolated private static func loadStatus() -> Result<StatusReport, HammerError> {
        let result = ProcessRunner.run(Config.patchEngineBinary, ["status", "--json"])

        switch result {
        case .failure(let failure):
            return .failure(failure)
        case .success(let data):
            do {
                let decoder = JSONDecoder()
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                return .success(try decoder.decode(StatusReport.self, from: data))
            } catch {
                return .failure(HammerError(message: "Invalid status JSON: \(error.localizedDescription)"))
            }
        }
    }
}
