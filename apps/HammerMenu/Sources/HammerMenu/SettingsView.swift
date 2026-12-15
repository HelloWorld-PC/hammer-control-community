import AppKit
import HammerMenuCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: StatusModel
    let onClose: () -> Void
    let onOpenHealth: () -> Void
    let onOpenHelp: () -> Void

    @State private var enginePath = ""
    @State private var hammerURL = ""
    @State private var saving = false
    @State private var showNotes = false
    @State private var notesVersion = Brand.version
    @State private var notesBody = ReleaseNotes.bundled
    @State private var notesURL: URL?
    @State private var showUninstall = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Back")

                Text("Settings")
                    .font(.system(size: 13, weight: .semibold))

                Spacer()
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 9)

            DividerLine()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if showsLicenseBanner {
                        LicenseBanner(
                            state: model.licenseState,
                            onOpenSupport: { model.open(Brand.support) }
                        )
                    }

                    engineSection

                    #if ENTERPRISE
                        if model.capabilities.controlPlane {
                            controlPlaneSection
                        }
                    #endif

                    startupSection
                    updatesSection
                    diagnosticsSection

                    #if !ENTERPRISE
                        dangerZone
                    #endif

                    if let error = model.error {
                        ErrorBanner(message: error)
                    }

                    if let message = model.actionMessage {
                        Text(message)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Spacer()

                        Button {
                            save()
                        } label: {
                            if saving {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text("Save changes")
                            }
                        }
                        .buttonStyle(PrimaryActionButtonStyle())
                        .controlSize(.regular)
                        .disabled(saving)
                    }
                }
                .padding(.horizontal, Layout.horizontal)
                .padding(.vertical, 14)
            }
        }
        .onAppear {
            enginePath = model.enginePath
            hammerURL = Config.hammerURL?.absoluteString ?? ""
        }
        .sheet(isPresented: $showNotes) {
            ReleaseNotesView(
                title: "What's new",
                version: notesVersion,
                notes: notesBody,
                url: notesURL,
                onClose: { showNotes = false }
            )
        }
    }

    private var engineSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Engine")

            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Text("hammer-control binary")
                        .font(.system(size: 11, weight: .medium))

                    HStack(spacing: 6) {
                        TextField(Config.defaultEnginePath, text: $enginePath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))

                        Button("Choose…") {
                            chooseEngine()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    HStack(spacing: 6) {
                        Circle()
                            .fill(Config.isExecutable(enginePath) ? Color.green : Color.orange)
                            .frame(width: 5, height: 5)

                        Text(
                            Config.isExecutable(enginePath)
                                ? "Executable found"
                                : "Not executable or missing"
                        )
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)

                        if let version = model.engineVersion {
                            Text("· \(version)")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    Text("The menu runs status and update commands locally. It does not open inbound ports.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var showsLicenseBanner: Bool {
        switch model.licenseState {
        case .missing, .invalid:
            return true
        default:
            return false
        }
    }

    #if ENTERPRISE
    private var controlPlaneSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Control plane")

            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Dashboard URL")
                        .font(.system(size: 11, weight: .medium))

                    TextField("https://app.hammercontrol.com", text: $hammerURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))

                    Text("Used only for the Dashboard action.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)

                    HStack(spacing: 8) {
                        Button("Open dashboard") {
                            model.openHammerControl()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Open evidence") {
                            if let base = Config.hammerURL {
                                model.open(base.appendingPathComponent("modules/evidence"))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    #endif

    private var startupSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Startup")

            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(
                        "Open Hammer Control at login",
                        isOn: Binding(
                            get: { model.launchAtLogin },
                            set: { model.setLaunchAtLogin($0) }
                        )
                    )
                    .font(.system(size: 11))

                    Toggle(
                        "Notify me about updates and run results",
                        isOn: Binding(
                            get: { model.notificationsEnabled },
                            set: { value in
                                Task {
                                    await model.setNotificationsEnabled(value)
                                }
                            }
                        )
                    )
                    .font(.system(size: 11))

                    HStack(spacing: 4) {
                        Text("Notifications require permission.")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)

                        Button("Open Notification Settings") {
                            model.openNotificationSettings()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Brand.forge)
                    }
                }
            }
        }
    }

    private var updatesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Updates")

            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("App")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        Spacer()

                        Text("v\(Brand.version) (\(Brand.build))")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                    }

                    HStack {
                        Text("Engine")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        Spacer()

                        Text(model.engineVersion.map { "v\($0)" } ?? "not reported")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                    }

                    if model.engineVersionMismatch {
                        Text("The app and engine versions differ. Install the matching HammerControl.pkg.")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    DividerLine()

                    if model.capabilities.selfUpdate {
                        Toggle(
                            "Check for updates automatically",
                            isOn: Binding(
                                get: { model.autoCheckUpdates },
                                set: { model.setAutoCheckUpdates($0) }
                            )
                        )
                        .font(.system(size: 11))
                    }

                    HStack(spacing: 8) {
                        if model.capabilities.selfUpdate {
                            Button {
                                Task {
                                    await model.checkForUpdates()
                                }
                            } label: {
                                if model.checkingForUpdates {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Text("Check for updates")
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(model.checkingForUpdates)
                        }

                        Button("What's new") {
                            notesVersion = Brand.version
                            notesBody = ReleaseNotes.bundled
                            notesURL = nil
                            showNotes = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()
                    }

                    if !model.capabilities.selfUpdate {
                        Button {
                            model.downloadLatestEnterprise()
                        } label: {
                            if model.installingUpdate {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Label("Download latest version", systemImage: "arrow.down.circle")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(model.installingUpdate)

                        Text("Opens the control plane download for your organization. Installer finishes the update.")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let message = model.updateCheckMessage {
                        Text(message)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }

                    if model.capabilities.selfUpdate,
                       let release = model.availableRelease,
                       release.isNewer
                    {
                        HStack(spacing: 8) {
                            if release.pkgURL != nil {
                                Button {
                                    model.installUpdate()
                                } label: {
                                    if model.installingUpdate {
                                        ProgressView()
                                            .controlSize(.small)
                                    } else {
                                        Label("Update and restart", systemImage: "arrow.down.circle.fill")
                                    }
                                }
                                .buttonStyle(PrimaryActionButtonStyle())
                                .controlSize(.small)
                                .disabled(model.installingUpdate)
                            } else {
                                Button("Open release") {
                                    model.open(release.url)
                                }
                                .buttonStyle(PrimaryActionButtonStyle())
                                .controlSize(.small)
                            }

                            Button("Release notes") {
                                notesVersion = release.version
                                notesBody = release.notes
                                notesURL = release.url
                                showNotes = true
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Spacer()
                        }

                        Text("The installer is checked against the release SHA-256 and notarized signature before Installer opens. Hammer Control quits and relaunches when the install finishes.")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let message = model.updateInstallMessage {
                        Text(message)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text(
                        model.capabilities.selfUpdate
                            ? "Automatic checks contact GitHub at most once a day. Manual checks always run."
                            : "Your administrator controls Hammer Control updates."
                    )
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var diagnosticsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Support")

            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Button("Reveal config") {
                            model.openConfigFile()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Open logs") {
                            model.openLogs()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Copy diagnostics") {
                            model.copyDiagnostics()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    HStack(spacing: 8) {
                        Button("Run diagnostics") {
                            onOpenHealth()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Help") {
                            onOpenHelp()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Text(Config.reportConfigURL.path)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }

    #if !ENTERPRISE
        private var dangerZone: some View {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Uninstall")

                Card {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Remove Hammer Control from this Mac, including the engine, helper and local state.")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Button("Uninstall Hammer Control…", role: .destructive) {
                            showUninstall = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .confirmationDialog(
                "Uninstall Hammer Control?",
                isPresented: $showUninstall,
                titleVisibility: .visible
            ) {
                Button("Uninstall", role: .destructive) {
                    model.uninstall()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the app, engine, helper, launchd jobs, logs and local state. This cannot be undone.")
            }
        }
    #endif

    private func chooseEngine() {
        NSApp.activate(ignoringOtherApps: true)

        let panel = NSOpenPanel()
        panel.title = "Choose hammer-control"
        panel.prompt = "Choose"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            enginePath = url.path
        }
    }

    private func save() {
        saving = true

        Task {
            let saved = await model.saveSettings(
                enginePath: enginePath,
                hammerURL: hammerURL
            )
            saving = false

            if saved {
                onClose()
            }
        }
    }
}

#Preview("Settings") {
    SettingsView(model: .preview(), onClose: {}, onOpenHealth: {}, onOpenHelp: {})
}
