import HammerMenuCore
import SwiftUI

struct HelpView: View {
    @ObservedObject var model: StatusModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Back")

                Text("Help")
                    .font(.system(size: 13, weight: .semibold))

                Spacer()
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 9)

            DividerLine()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Hammer Control is not updating")
                                .font(.system(size: 12, weight: .semibold))

                            Text("Start with Health. It checks the engine, helper, catalog, schedule and prompt component. Then open the logs for the failing run.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 8) {
                                Button("Run diagnostics") {
                                    Task {
                                        await model.runDoctor()
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Open logs") {
                                    model.openLogs()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }

                    topics

                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Privacy")
                                .font(.system(size: 12, weight: .semibold))

                            Text("Status and updates are local. The app does not upload status, logs or diagnostics. Copy diagnostics only when you choose to share them.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    HStack(spacing: 8) {
                        Button {
                            model.copyDiagnostics()
                            model.open(Brand.support)
                        } label: {
                            Label("Copy diagnostics and contact support", systemImage: "envelope")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Brand.forge)
                        .controlSize(.small)

                        Button("Choose your persona") {
                            model.open(Brand.personas)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Documentation") {
                            model.open(Brand.docs)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()
                    }
                }
                .padding(.horizontal, Layout.horizontal)
                .padding(.vertical, 14)
            }
        }
    }

    private var topics: some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionHeader(title: "Common questions")

            disclosure(
                "The engine is missing",
                "The installer places the engine at \(Config.defaultEnginePath). If it is missing, reinstall the package. Settings also lets you choose a different binary for development."
            )
            disclosure(
                "An app will not install",
                "An app may be running, waiting on a deferral, or blocked by policy. Open the app detail and History for the last reason. Closing the app often lets the next run finish."
            )
            disclosure(
                "Deferring an update",
                "Use Defer in the menu bar for every pending update, or open one app and use its Defer menu. Choices are 1 hour, 4 hours or tomorrow. Your organization can cap the number of deferrals and set a deadline; the deadline overrides a pending deferral."
            )
            disclosure(
                "The login item is off",
                "Open Settings and turn on Open Hammer Control at login. The login item requires the signed app in /Applications."
            )
            disclosure(
                "Notifications do not appear",
                "Turn on notifications in Settings, then allow Hammer Control in System Settings, Notifications. A development build launched with swift run cannot deliver notifications."
            )
            disclosure(
                "Which persona am I on?",
                "Open the Choose your persona guide. Local Mac needs no account and no control plane. A managed fleet has a control plane URL and an ingest token in the managed profile. Ask your administrator which persona your Mac uses."
            )
            disclosure(
                "What data leaves this Mac",
                "The app reads local engine state. If your organization configures fleet reporting, the engine sends a status snapshot to the control plane. The Dashboard button opens the web app in your browser. Automatic update checks contact GitHub at most once a day and can be turned off in Settings; manual checks always run when you ask."
            )
        }
    }

    private func disclosure(_ title: String, _ body: String) -> some View {
        DisclosureGroup {
            Text(body)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 5)
                .padding(.leading, 2)
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .medium))
        }
        .padding(10)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
    }
}

#Preview("Help") {
    HelpView(model: .preview(), onClose: {})
}
