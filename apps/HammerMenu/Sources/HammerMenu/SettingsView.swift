import AppKit
import HammerMenuCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: StatusModel
    let onClose: () -> Void

    @State private var enginePath = ""
    @State private var hammerURL = ""
    @State private var saving = false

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
                    engineSection
                    controlPlaneSection
                    startupSection
                    diagnosticsSection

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
                        .buttonStyle(.borderedProminent)
                        .tint(Brand.forge)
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
    }

    private var engineSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Engine")

            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Text("patch-engine binary")
                        .font(.system(size: 11, weight: .medium))

                    HStack(spacing: 6) {
                        TextField("/usr/local/bin/patch-engine", text: $enginePath)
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
                }
            }
        }
    }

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

                    Text("Notifications require permission in System Settings.")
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

                    Text(Config.reportConfigURL.path)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }

    private func chooseEngine() {
        NSApp.activate(ignoringOtherApps: true)

        let panel = NSOpenPanel()
        panel.title = "Choose patch-engine"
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
    SettingsView(model: .preview(), onClose: {})
}
