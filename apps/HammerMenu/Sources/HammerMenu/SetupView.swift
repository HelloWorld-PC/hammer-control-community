import AppKit
import HammerMenuCore
import SwiftUI

struct SetupView: View {
    @ObservedObject var model: StatusModel
    let onOpenSettings: () -> Void

    @State private var choosing = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    BrandMark(size: 44)

                    Text("Connect hammer-control")
                        .font(.system(size: 18, weight: .semibold))

                    Text("Hammer Control reads local status and runs updates. Install the open engine once, then choose its binary here.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 300)
                }

                if let detected = Config.detectedEnginePath() {
                    Card {
                        HStack(spacing: 9) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)

                            VStack(alignment: .leading, spacing: 1) {
                                Text("Engine found")
                                    .font(.system(size: 11, weight: .medium))

                                Text(detected)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer()
                        }
                    }
                }

                VStack(spacing: 8) {
                    Button {
                        chooseEngine()
                    } label: {
                        Label("Choose hammer-control…", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.forge)
                    .controlSize(.regular)
                    .disabled(choosing)

                    if let detected = Config.detectedEnginePath() {
                        Button {
                            use(detected)
                        } label: {
                            Label("Use detected engine", systemImage: "checkmark")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                    }

                    Button {
                        model.open(Brand.installGuide)
                    } label: {
                        Label("Open install guide", systemImage: "book")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                    Button("Check again") {
                        model.refresh()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Brand.forge)
                    .disabled(model.loading)
                }
                .frame(maxWidth: 300)

                if let error = model.error {
                    ErrorBanner(
                        message: error,
                        retry: { model.refresh() },
                        secondaryTitle: "Advanced settings",
                        secondary: onOpenSettings
                    )
                    .frame(maxWidth: 320)
                }

                Text(enginePath)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 320)
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 22)
        }
        .frame(minHeight: 320, maxHeight: 480)
    }

    private var enginePath: String {
        Config.isExecutable(Config.patchEngineBinary)
            ? Config.patchEngineBinary
            : "No engine selected"
    }

    private func chooseEngine() {
        NSApp.activate(ignoringOtherApps: true)

        let panel = NSOpenPanel()
        panel.title = "Choose hammer-control"
        panel.prompt = "Choose"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        choosing = true

        panel.begin { response in
            choosing = false

            guard response == .OK, let url = panel.url else {
                return
            }

            use(url.path)
        }
    }

    private func use(_ path: String) {
        Task {
            await model.useEnginePath(path)
        }
    }
}

#Preview("Setup") {
    SetupView(model: .preview(status: nil), onOpenSettings: {})
}
