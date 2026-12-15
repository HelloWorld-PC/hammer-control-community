import Foundation
import HammerMenuCore
import SwiftUI

struct OverviewView: View {
    @ObservedObject var model: StatusModel
    let onShowUpdates: () -> Void
    let onShowApps: () -> Void
    let onOpenSettings: () -> Void
    var onInstall: (() -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                if showsLicenseBanner {
                    LicenseBanner(
                        state: model.licenseState,
                        onOpenSupport: { model.open(Brand.support) }
                    )
                }

                if let status = model.status {
                    hero(status)
                    metrics(status)

                    if status.posture != nil {
                        PosturePanel(model: model, onShowUpdates: onShowUpdates)
                    }

                    nextUp(status)

                    #if ENTERPRISE
                        if !status.managedApps.isEmpty || status.catalog != nil {
                            fleet(status)
                        }
                    #endif

                    #if !ENTERPRISE
                        enterpriseCard
                    #endif

                    if let run = status.recentRuns.last {
                        lastRun(run)
                    }

                    #if ENTERPRISE
                        if model.capabilities.controlPlane {
                            controlPlane(status)
                        }

                        ThisMacPanel(model: model)
                    #endif

                    if let lastError = status.lastError, !lastError.isEmpty {
                        engineIssue(lastError)
                    }
                } else if model.loading || !model.hasLoadedOnce {
                    loadingState
                } else if let error = model.error, !error.isEmpty {
                    errorState(error)
                } else if !model.engineAvailable {
                    setupPrompt
                } else {
                    errorState("The engine did not return a status report.")
                }
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var loadingState: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)

            VStack(spacing: 4) {
                Text("Reading this Mac")
                    .font(.system(size: 16, weight: .semibold))

                Text("Checking the engine, signed catalog, posture and app state. This can take a few seconds.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }

            VStack(alignment: .leading, spacing: 8) {
                loadingStep("Engine", "Reading local status")
                loadingStep("Catalog", "Verifying the signed manifest")
                loadingStep("Posture", "Checking FileVault, firewall and SIP")
            }
            .padding(12)
            .background(
                Color.primary.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func loadingStep(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "circle.fill")
                .font(.system(size: 5))
                .foregroundStyle(.tertiary)
                .padding(.top, 5)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))

                Text(detail)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 10) {
            EmptyStateView(
                icon: "exclamationmark.triangle",
                title: "Could not read this Mac",
                message: message
            )

            HStack {
                Button("Try again") {
                    Task { await model.checkNow() }
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .controlSize(.regular)

                Button("Open settings", action: onOpenSettings)
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var setupPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            EmptyStateView(
                icon: "wrench.and.screwdriver",
                title: "Engine not found",
                message: "Hammer Control could not find the local engine. Install the package or choose the binary in Settings."
            )

            HStack {
                Button("Open settings", action: onOpenSettings)
                    .buttonStyle(PrimaryActionButtonStyle())
                    .controlSize(.regular)

                Button("Install guide") {
                    model.open(Brand.installGuide)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func hero(_ status: StatusReport) -> some View {
        let upToDate = status.isUpToDate
        let deferred = model.allPendingDeferred
        let tint: Color = upToDate ? .green : (deferred ? .orange : Brand.forge)
        let icon = upToDate
            ? "checkmark.seal.fill"
            : (deferred ? "clock.fill" : "arrow.down.circle.fill")
        let title = upToDate
            ? (model.edition == .community ? "Everything is up to date" : "Fleet is up to date")
            : (deferred ? "Updates are deferred" : "Updates are ready")
        let detail = upToDate
            ? "No pending app updates."
            : (deferred && model.nextDeferral != nil
                ? "Next attempt \(Format.timestamp(epoch: model.nextDeferral))"
                : names(status))

        return HStack(alignment: .center, spacing: 14) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.12))
                    .frame(width: 46, height: 46)

                Image(systemName: icon)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))

                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                if let lastCheck = status.lastCheck {
                    Text("Last check \(Format.timestamp(epoch: lastCheck))")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer(minLength: 0)

            if !upToDate, let onInstall {
                HStack(spacing: 6) {
                    Button("Install now", action: onInstall)
                        .buttonStyle(PrimaryActionButtonStyle())
                        .controlSize(.small)

                    Menu {
                        ForEach(DeferPeriod.allCases) { period in
                            Button("Defer \(period.label)") {
                                model.deferUpdates(period: period)
                            }
                        }
                    } label: {
                        Label("Defer", systemImage: "clock")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .menuStyle(.borderlessButton)
                    .controlSize(.small)
                    .disabled(
                        model.running ||
                            model.deferring ||
                            model.allPendingDeferred ||
                            (status.deferralsLeft) == 0
                    )
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                .fill(tint.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                .strokeBorder(tint.opacity(0.16))
        )
    }

    private func metrics(_ status: StatusReport) -> some View {
        HStack(spacing: 8) {
            MetricCard(
                label: "Pending",
                value: "\(status.pendingCount)",
                detail: status.pendingCount == 1 ? "app" : "apps",
                tint: status.pendingCount > 0 ? Brand.forge : .primary
            )

            MetricCard(
                label: "Deferrals",
                value: "\(status.deferralsLeft)",
                detail: "remaining",
                tint: status.deferralsLeft > 0 ? .orange : .primary
            )

            MetricCard(
                label: "Next check",
                value: nextCheckValue(status),
                detail: intervalLabel(status),
                tint: .primary
            )
        }
    }

    private func nextCheckValue(_ status: StatusReport) -> String {
        guard let next = status.nextCheck else {
            return "Not set"
        }

        return Format.timestamp(epoch: next)
    }

    private func intervalLabel(_ status: StatusReport) -> String {
        guard status.effectiveIntervalHours > 0 else {
            return "policy"
        }

        return "every \(status.effectiveIntervalHours)h"
    }

    #if !ENTERPRISE
        private var enterpriseCard: some View {
            Card {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Image(systemName: "building.2")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Brand.forge)

                        Text("Hammer Control Enterprise")
                            .font(.system(size: 12, weight: .semibold))
                    }

                    Text("Run this across your Macs with policy, audit evidence, SSO and Jamf.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button("Explore Enterprise") {
                        model.open(Brand.enterprise)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    #endif

    @ViewBuilder
    private func nextUp(_ status: StatusReport) -> some View {
        if !status.pendingUpdates.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                SectionHeader(
                    title: "Next up",
                    actionTitle: status.pendingUpdates.count > 3 ? "View all" : nil,
                    action: status.pendingUpdates.count > 3 ? onShowUpdates : nil
                )

                ForEach(status.pendingUpdates.prefix(3)) { update in
                    updateRow(update)
                }
            }
        }
    }

    private func updateRow(_ update: PendingUpdate) -> some View {
        HStack(spacing: 10) {
            AppIconView(url: update.logoUrl, size: 28, fallback: "app.dashed")

            VStack(alignment: .leading, spacing: 1) {
                Text(update.app)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)

                Text(versionLine(update))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if update.deferralsLeft > 0 {
                StatusPill(
                    label: "\(update.deferralsLeft) deferrals",
                    color: .orange,
                    icon: "clock"
                )
            }
        }
        .padding(9)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
    }

    @ViewBuilder
    private func fleet(_ status: StatusReport) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionHeader(title: "Fleet", actionTitle: "View all", action: onShowApps)

            Card {
                VStack(alignment: .leading, spacing: 9) {
                    if let catalog = status.catalog {
                        HStack(alignment: .firstTextBaseline) {
                            Label("Catalog", systemImage: "shippingbox")
                                .font(.system(size: 11, weight: .medium))

                            Spacer()

                            Text("Schema \(catalog.schemaVersion)")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }

                        Text(catalogLabel(catalog))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        Text("Loaded \(Format.timestamp(epoch: catalog.loadedAt))")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }

                    if !status.managedApps.isEmpty {
                        if status.catalog != nil {
                            DividerLine()
                        }

                        HStack {
                            Label(
                                "\(Format.count(status.managedApps.count, "managed app"))",
                                systemImage: "checkmark.shield"
                            )
                            .font(.system(size: 11, weight: .medium))

                            Spacer()

                            Text(managerSummary(status.managedApps))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    private func lastRun(_ run: RunSummary) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionHeader(title: "Last run")

            Card {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: StatusStyle.icon(for: run.outcome))
                        .font(.system(size: 13))
                        .foregroundStyle(StatusStyle.color(for: run.outcome))

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(Format.outcomeLabel(run.outcome))
                                .font(.system(size: 12, weight: .medium))

                            Spacer()

                            Text(Format.timestamp(epoch: run.at))
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }

                        Text("\(run.installed) installed · \(run.failed) failed")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()

                        if let detail = run.detail, !detail.isEmpty {
                            Text(detail)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                                .lineLimit(2)
                        }
                    }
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
    private func controlPlane(_ status: StatusReport) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionHeader(title: "Fleet")

            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Fleet status, evidence and audit history live in the Hammer Control web app. The local menu works without an account.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let lastReport = status.lastReport {
                        HStack {
                            Text("Last report")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)

                            Spacer()

                            Text(Format.timestamp(epoch: lastReport))
                                .font(.system(size: 10))
                                .foregroundStyle(.primary)
                        }
                    } else {
                        Text("Fleet reporting is not configured by your organization.")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }

                    if let error = status.lastReportError, !error.isEmpty {
                        Text("Last report failed: \(error)")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 8) {
                        Button("Open dashboard") {
                            model.openHammerControl()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Open evidence") {
                            if let base = Config.hammerURL {
                                model.open(base.appendingPathComponent("modules/evidence"))
                            } else {
                                onOpenSettings()
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()
                    }
                }
            }
        }
    }

    #endif

    private func engineIssue(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionHeader(title: "Engine reported")

            ErrorBanner(
                message: message,
                retry: { model.refresh() },
                secondaryTitle: "Open logs",
                secondary: { model.openLogs() }
            )
        }
    }

    private func names(_ status: StatusReport) -> String {
        let apps = status.pendingUpdates.prefix(3).map(\.app)
        let remaining = status.pendingUpdates.count - apps.count
        let suffix = remaining > 0 ? " and \(remaining) more" : ""

        return apps.joined(separator: ", ") + suffix
    }

    private func versionLine(_ update: PendingUpdate) -> String {
        "\(Format.version(update.installedVersion)) → \(Format.version(update.latestVersion))"
    }

    private func catalogLabel(_ catalog: CatalogStatus) -> String {
        guard let url = URL(string: catalog.source), let host = url.host else {
            return "Local signed catalog"
        }

        return host == "github.com" ? "Signed release catalog" : host
    }

    private func managerSummary(_ apps: [ManagedApp]) -> String {
        let managers = Array(Set(apps.map(\.manager))).sorted()

        if managers.count == 1 {
            return managers[0]
        }

        return "\(managers.count) managers"
    }
}

#Preview("Overview") {
    OverviewView(model: .preview(), onShowUpdates: {}, onShowApps: {}, onOpenSettings: {})
}
