import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: StatusModel
    let onBack: () -> Void

    @State private var enginePath = ""
    @State private var controlURL = ""
    @State private var loaded = false

    private var bundled: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    var body: some View {
        VStack(spacing: 0) {
            MenuSubHeader(title: "Settings", onBack: onBack)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    field(
                        "Engine binary",
                        text: $enginePath,
                        placeholder: "/usr/local/bin/patch-engine"
                    )

                    field(
                        "Control plane",
                        text: $controlURL,
                        placeholder: "https://app.hammercontrol.com"
                    )

                    Toggle(
                        "Open at login",
                        isOn: Binding(
                            get: { model.launchAtLogin },
                            set: { model.setLaunchAtLogin($0) }
                        )
                    )
                    .toggleStyle(.switch)
                    .font(.system(size: 11))
                    .disabled(!bundled)

                    if !bundled {
                        Text("Available when Hammer Control is installed as an app.")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }

                    HStack(spacing: 8) {
                        Button("Open config folder") {
                            model.open(Config.supportDirectory)
                        }
                        .buttonStyle(.bordered)

                        Spacer()

                        Button("Save") {
                            model.saveSettings(enginePath: enginePath, hammerURL: controlURL)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Brand.forge)
                        .disabled(model.loading)
                    }
                    .controlSize(.small)

                    if let message = model.actionMessage {
                        Text(message)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }

                    Text("Stored in ~/Library/Application Support/hammer-control/report.env")
                        .font(.system(size: 8))
                        .foregroundStyle(.tertiary)
                        .textSelection(.enabled)
                }
                .padding(14)
            }
        }
        .onAppear {
            guard !loaded else { return }

            enginePath = Config.patchEngineBinary
            controlURL = Config.hammerURL?.absoluteString ?? ""
            loaded = true
        }
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .medium))

            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 10))
        }
    }
}
