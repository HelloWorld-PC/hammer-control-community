import HammerMenuCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: StatusModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openWindow) private var openWindow

    @State private var tab: Tab = .overview
    @State private var route: Route = .main
    @State private var showRunConfirmation = false
    @State private var selectedUpdate: PendingUpdate?

    enum Tab: String, CaseIterable, Hashable, Identifiable {
        case overview
        case updates
        case activity
        case apps
        case utilities

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview: return "Overview"
            case .updates: return "Updates"
            case .activity: return "Activity"
            case .apps: return "Apps"
            case .utilities: return "Utilities"
            }
        }
    }

    enum Route: Equatable {
        case main
        case settings
        case about
        case changelog
        case health
        case help
    }

    var body: some View {
        ZStack {
            PanelBackground()

            VStack(spacing: 0) {
                header

                DividerLine()

                Group {
                    if route == .settings {
                        SettingsView(
                            model: model,
                            onClose: { route = .main },
                            onOpenHealth: { route = .health },
                            onOpenHelp: { route = .help }
                        )
                    } else if route == .about {
                        AboutView(
                            onClose: { route = .main },
                            onOpenChangelog: { route = .changelog },
                            edition: model.edition,
                            licenseState: model.licenseState
                        )
                    } else if route == .changelog {
                        ChangelogView { route = .about }
                    } else if route == .health {
                        HealthView(model: model) { route = .main }
                    } else if route == .help {
                        HelpView(model: model) { route = .main }
                    } else if model.needsSetup {
                        SetupView(model: model) { route = .settings }
                    } else {
                        tabBar
                        errorBanner
                        content
                        DividerLine()
                        actionBar
                    }
                }
                .id(route)
                .transition(.opacity)

                DividerLine()
                footer
            }
        }
        .frame(width: Layout.width)
        .overlay(alignment: .top) {
            if let toast = model.toast {
                ToastView(toast: toast, onDismiss: { model.dismissToast() })
                    .padding(.top, 12)
                    .padding(.horizontal, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.86), value: model.toast)
        .animation(reduceMotion ? nil : Motion.route, value: route)
        .onAppear {
            if model.openSettingsOnNextShow {
                model.openSettingsOnNextShow = false
                route = .settings
            }

            if model.showOverviewOnNextShow {
                model.showOverviewOnNextShow = false
                route = .main
                tab = .overview
            }

            model.refresh()
            model.startAutoRefresh()
        }
        .onDisappear {
            model.stopAutoRefresh()
        }
        .confirmationDialog(
            runConfirmationTitle,
            isPresented: $showRunConfirmation,
            titleVisibility: .visible
        ) {
            Button("Install now") {
                model.runUpdate()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This runs hammer-control with your current policy. Some installs may require a restart.")
        }
        .sheet(item: $selectedUpdate) { update in
            AppDetailView(model: model, update: update)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            BrandLockup(subtitle: subtitle, size: 26, edition: model.edition)

            Spacer(minLength: 8)

            #if ENTERPRISE
                IconButton(systemName: "macwindow", help: "Open the main window") {
                    openWindow(id: "enterprise")
                }
            #endif

            if model.loading {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.8)
            }

            IconButton(
                systemName: "arrow.clockwise",
                help: "Refresh status",
                disabled: model.loading || model.running
            ) {
                tab = .overview
                route = .main
                model.refresh()
            }

            Menu {
                menu
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("More actions")
        }
        .padding(.horizontal, Layout.horizontal)
        .padding(.vertical, 11)
    }

    private var subtitle: String {
        if model.loading && model.status == nil {
            return "Checking status…"
        }

        if model.needsSetup {
            return "hammer-control not found"
        }

        if model.error != nil {
            return "Needs attention"
        }

        if let status = model.status {
            return status.isUpToDate
                ? "Up to date"
                : "\(Format.count(status.pendingCount, "update")) ready"
        }

        return "Not connected"
    }

    @ViewBuilder
    private var menu: some View {
        Button {
            showRunConfirmation = true
        } label: {
            Label("Install updates", systemImage: "arrow.down.circle")
        }
        .disabled(model.running || model.loading || (model.status?.pendingCount ?? 0) == 0)
        .keyboardShortcut("u", modifiers: .command)

        Button {
            model.refresh()
        } label: {
            Label("Check status", systemImage: "arrow.clockwise")
        }
        .disabled(model.loading)
        .keyboardShortcut("r", modifiers: .command)

        #if ENTERPRISE
            if model.capabilities.controlPlane {
                Button {
                    model.openHammerControl()
                } label: {
                    Label("Open dashboard", systemImage: "safari")
                }
            }
        #endif

        Divider()

        Button {
            model.openLogs()
        } label: {
            Label("Open logs", systemImage: "doc.text")
        }

        Button {
            model.copyDiagnostics()
        } label: {
            Label("Copy diagnostics", systemImage: "doc.on.doc")
        }

        Button {
            route = .health
        } label: {
            Label("Run diagnostics", systemImage: "stethoscope")
        }

        Button {
            route = .help
        } label: {
            Label("Help", systemImage: "questionmark.circle")
        }

        if model.capabilities.selfUpdate {
            Button {
                model.open(Brand.releases)
            } label: {
                Label("Check for app updates", systemImage: "arrow.triangle.2.circlepath")
            }

            if let release = model.availableRelease, release.isNewer, release.pkgURL != nil {
                Button {
                    model.installUpdate()
                } label: {
                    Label("Update and restart", systemImage: "arrow.down.circle")
                }
                .help("Install Hammer Control \(release.version) and relaunch.")
                .disabled(model.installingUpdate)
            }
        }

        Divider()

        Button {
            route = .settings
        } label: {
            Label("Settings…", systemImage: "gearshape")
        }
        .keyboardShortcut(",", modifiers: .command)

        Button {
            route = .about
        } label: {
            Label("About \(Brand.displayName)", systemImage: "info.circle")
        }

        Button {
            route = .changelog
        } label: {
            Label("Changelog", systemImage: "list.bullet.rectangle")
        }

        Divider()

        Button {
            model.quit()
        } label: {
            Label("Quit \(Brand.displayName)", systemImage: "power")
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    HStack(spacing: 4) {
                        Text(item.title)
                            .font(.system(size: 10, weight: tab == item ? .semibold : .medium))

                        if item == .updates, let count = model.status?.pendingCount, count > 0 {
                            Text("\(count)")
                                .font(.system(size: 9, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Brand.forge, in: Capsule())
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(
                        tab == item ? Color.primary.opacity(0.10) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(tab == item ? .primary : .secondary)
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
        .padding(.horizontal, Layout.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .animation(reduceMotion ? nil : Motion.snappy, value: tab)
        .animation(reduceMotion ? nil : Motion.badge, value: model.status?.pendingCount)
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let error = model.error, !model.needsSetup {
            ErrorBanner(
                message: error,
                retry: { model.refresh() },
                secondaryTitle: "Open settings",
                secondary: { route = .settings }
            )
            .padding(.horizontal, Layout.horizontal)
            .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .overview:
            OverviewView(
                model: model,
                onShowUpdates: { tab = .updates },
                onShowApps: { tab = .apps },
                onOpenSettings: { route = .settings }
            )
        case .updates:
            UpdatesView(model: model) { update in
                selectedUpdate = update
            }
        case .activity:
            ActivityView(model: model)
        case .apps:
            AppsView(model: model)
        case .utilities:
            UtilitiesView(model: model)
        }
    }

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.running {
                HStack(spacing: 9) {
                    ProgressView()
                        .controlSize(.small)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Installing updates…")
                            .font(.system(size: 12, weight: .medium))

                        if let started = model.runStartedAt {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text("Running for \(Format.elapsed(since: started, now: context.date))")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }

                    Spacer()

                    Button("Cancel") {
                        model.cancelRun()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(11)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            } else {
                HStack(spacing: 8) {
                    Button {
                        showRunConfirmation = true
                    } label: {
                        Label(
                            model.allPendingDeferred
                                ? "Deferred"
                                : (model.status?.pendingCount ?? 0) > 0
                                    ? "Install \(model.status?.pendingCount ?? 0)"
                                    : "Up to date",
                            systemImage: model.allPendingDeferred ? "clock" : "arrow.down.circle.fill"
                        )
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                    .controlSize(.regular)
                    .disabled(
                        model.loading ||
                            model.allPendingDeferred ||
                            (model.status?.pendingCount ?? 0) == 0
                    )

                    deferMenu

                    #if ENTERPRISE
                        if model.capabilities.controlPlane {
                            Button {
                                model.openHammerControl()
                            } label: {
                                Label("Dashboard", systemImage: "safari")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                        }
                    #endif

                    Button {
                        model.openLogs()
                    } label: {
                        Image(systemName: "doc.text")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .help("Open logs")

                    Spacer()
                }

                if model.allPendingDeferred, let next = model.nextDeferral {
                    Text("Deferred \(Format.timestamp(epoch: next)).")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            if let message = model.actionMessage {
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, Layout.horizontal)
        .padding(.vertical, 10)
    }

    private var deferMenu: some View {
        Menu {
            ForEach(DeferPeriod.allCases) { period in
                Button(period.label) {
                    model.deferUpdates(period: period)
                }
            }
        } label: {
            Label("Defer", systemImage: "clock")
        }
        .menuStyle(.borderedButton)
        .controlSize(.regular)
        .disabled(
            model.loading ||
                model.running ||
                model.deferring ||
                model.allPendingDeferred ||
                (model.status?.pendingCount ?? 0) == 0 ||
                (model.status?.deferralsLeft ?? 0) == 0
        )
        .help("Defer pending updates")
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if let lastChecked = model.lastChecked {
                Circle()
                    .fill(model.error == nil ? Color.green : Color.orange)
                    .frame(width: 5, height: 5)

                Text("Checked \(Format.timestamp(lastChecked))")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            } else {
                Text("Local status only")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }

            if let version = model.engineVersion {
                Text("·")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)

                Text("Engine \(version)")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Button {
                route = .about
            } label: {
                Text("v\(Brand.version)")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
            .buttonStyle(.plain)
            .help("About \(Brand.displayName)")
        }
        .padding(.horizontal, Layout.horizontal)
        .padding(.vertical, 7)
    }

    private var runConfirmationTitle: String {
        let count = model.status?.pendingCount ?? 0

        if count == 0 {
            return "Run hammer-control?"
        }

        return "Install \(Format.count(count, "update"))?"
    }
}

#Preview("Hammer Control") {
    ContentView(model: .preview())
}
