#if ENTERPRISE
import HammerMenuCore
import SwiftUI

/// The Enterprise shell. Community stays a compact menu bar panel; Enterprise
/// opens a real window with navigation, a license header and the full app views.
struct EnterpriseWindowView: View {
    @ObservedObject var model: StatusModel
    @State private var section: Section = .overview
    @State private var selectedUpdate: PendingUpdate?
    @State private var showRunConfirmation = false
    @State private var showEnterpriseUpdate = false
    @State private var checkingRelease = false

    enum Section: String, CaseIterable, Identifiable {
        case overview
        case updates
        case activity
        case apps
        case utilities
        case profile
        case settings
        case changelog
        case about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview: return "Overview"
            case .updates: return "Updates"
            case .activity: return "Activity"
            case .apps: return "Apps"
            case .utilities: return "Utilities"
            case .profile: return "This Mac"
            case .settings: return "Settings"
            case .changelog: return "Changelog"
            case .about: return "About"
            }
        }

        var showsInSidebar: Bool {
            switch self {
            case .changelog, .about:
                return false
            default:
                return true
            }
        }

        var icon: String {
            switch self {
            case .overview: return "gauge"
            case .updates: return "arrow.down.circle"
            case .activity: return "clock.arrow.circlepath"
            case .apps: return "square.grid.2x2"
            case .utilities: return "sparkles"
            case .profile: return "laptopcomputer"
            case .settings: return "gearshape"
            case .changelog: return "list.bullet.rectangle"
            case .about: return "info.circle"
            }
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            PanelBackground()

            HStack(spacing: 0) {
                sidebar
                Divider()
                detail
            }
        }
        .frame(minWidth: 960, minHeight: 640)
        .overlay(alignment: .top) {
            if let toast = model.toast {
                ToastView(toast: toast, onDismiss: { model.dismissToast() })
                    .padding(.top, 12)
                    .padding(.horizontal, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.86), value: model.toast)
        .onChange(of: model.openSettingsOnNextShow) { shouldOpen in
            if shouldOpen {
                model.openSettingsOnNextShow = false
                section = .settings
            }
        }
        .onChange(of: model.showOverviewOnNextShow) { shouldOpen in
            if shouldOpen {
                model.showOverviewOnNextShow = false
                section = .overview
            }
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
        .sheet(isPresented: $showEnterpriseUpdate) {
            EnterpriseUpdateView(model: model)
        }
        .onAppear {
            model.refresh()
            model.startAutoRefresh()
        }
    }

    private var runConfirmationTitle: String {
        let count = model.status?.pendingCount ?? 0

        if count == 0 {
            return "Run hammer-control?"
        }

        return "Install \(Format.count(count, "update"))?"
    }

    private var releaseStatus: String {
        if model.installingUpdate {
            return "Downloading update"
        }

        if checkingRelease {
            return "Checking for a new version…"
        }

        if model.enterpriseUpdateAvailable, let release = model.latestEnterpriseRelease {
            return "Update to v\(release.version)"
        }

        return "You are up to date"
    }

    private func checkForRelease() {
        guard !checkingRelease, !model.installingUpdate else {
            return
        }

        checkingRelease = true

        Task {
            await model.refreshEnterpriseRelease()
            checkingRelease = false

            if let release = model.latestEnterpriseRelease,
               VersionComparator.compare(release.version, Brand.version) == .orderedDescending
            {
                model.showToast(
                    title: "Update available",
                    detail: "v\(release.version) is ready to download.",
                    kind: .info
                )
            } else {
                model.showToast(
                    title: "You are up to date",
                    detail: "v\(Brand.version) is the latest version.",
                    kind: .success
                )
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    BrandMark(size: 30)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(Brand.productName)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)

                        EditionPill(edition: model.edition, compact: true)
                    }
                }

                licenseLine

                if let status = model.status {
                    Text(status.isUpToDate ? "Everything is current" : "\(status.pendingCount) updates ready")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)

                    if status.deferralsLeft > 0 {
                        Text("\(status.deferralsLeft) deferrals left")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                }

                CheckNowButton(
                    model: model,
                    kind: .plain,
                    size: .small,
                    title: "Send a report",
                    busyTitle: "Sending…"
                )
            }
            .padding(14)

            DividerLine()

            VStack(alignment: .leading, spacing: 2) {
                ForEach(Section.allCases.filter(\.showsInSidebar)) { item in
                    Button {
                        section = item
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.icon)
                                .font(.system(size: 12))
                                .frame(width: 18)

                            Text(item.title)
                                .font(
                                    .system(
                                        size: 12,
                                        weight: section == item ? .semibold : .regular
                                    )
                                )

                            Spacer()

                            if item == .updates,
                               let count = model.status?.pendingCount,
                               count > 0
                            {
                                Text("\(count)")
                                    .font(.system(size: 9, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Brand.forge, in: Capsule())
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(
                            section == item ? Color.primary.opacity(0.08) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(section == item ? .primary : .secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)

            Spacer()

            DividerLine()

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text("v\(Brand.versionLabel)")
                        .font(.system(size: 9))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)

                    if model.enterpriseUpdateAvailable,
                       let release = model.latestEnterpriseRelease
                    {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.tertiary)

                        Text("v\(release.version)")
                            .font(.system(size: 9, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Brand.forge)
                    }

                    Spacer()

                    Button {
                        if model.enterpriseUpdateAvailable || model.installingUpdate {
                            showEnterpriseUpdate = true
                        } else {
                            checkForRelease()
                        }
                    } label: {
                        if checkingRelease {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10, weight: .medium))
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(
                        model.enterpriseUpdateAvailable ? Brand.forge : Color.secondary
                    )
                    .help(
                        model.enterpriseUpdateAvailable
                            ? "Update to v\(model.latestEnterpriseRelease?.version ?? "the latest version")"
                            : "Check for a new version"
                    )
                    .disabled(model.installingUpdate || checkingRelease)
                }

                Text(releaseStatus)
                    .font(.system(size: 9))
                    .foregroundStyle(
                        model.enterpriseUpdateAvailable ? Brand.forge : Color.secondary
                    )
            }
            .padding(14)
        }
        .frame(width: 232)
    }

    @ViewBuilder
    private var licenseLine: some View {
        switch model.licenseState {
        case .licensed(let license):
            Text("Licensed to \(license.organization)")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        case .missing:
            Text("License required")
                .font(.system(size: 9))
                .foregroundStyle(.orange)
        case .invalid:
            Text("License invalid")
                .font(.system(size: 9))
                .foregroundStyle(.red)
        case .community:
            EmptyView()
        }
    }

    private var detail: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)

            sectionContent
                .frame(maxWidth: Layout.pageWidth)
                .frame(maxHeight: .infinity)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .overview:
            OverviewView(
                model: model,
                onShowUpdates: { section = .updates },
                onShowApps: { section = .apps },
                onOpenSettings: { section = .settings },
                onInstall: { showRunConfirmation = true }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .updates:
            UpdatesView(model: model) { update in
                selectedUpdate = update
            }
                .frame(maxWidth: .infinity)
        case .activity:
            ActivityView(model: model)
                .frame(maxWidth: .infinity)
        case .apps:
            AppsView(model: model)
                .frame(maxWidth: .infinity)
        case .utilities:
            UtilitiesView(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .profile:
            ProfileView(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .settings:
            SettingsView(
                model: model,
                onClose: { section = .overview },
                onOpenHealth: { section = .overview },
                onOpenHelp: { section = .about }
            )
        case .changelog:
            ChangelogView { section = .about }
        case .about:
            AboutView(
                onClose: { section = .overview },
                onOpenChangelog: { section = .changelog },
                edition: model.edition,
                licenseState: model.licenseState
            )
        }
    }
}

#endif
