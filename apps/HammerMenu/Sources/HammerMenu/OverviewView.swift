import SwiftUI

struct OverviewView: View {
    @ObservedObject var model: StatusModel
    let onShowUpdates: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let error = model.error {
                    errorCard(error)
                } else if let status = model.status {
                    hero(status)
                    metrics(status)
                    nextUp(status)

                    if let run = status.recentRuns.first {
                        lastRun(run)
                    }
                } else {
                    MenuEmptyState(
                        icon: "hourglass",
                        title: "Reading patch-engine…",
                        message: "The menu reads local status only."
                    )
                }
            }
            .padding(14)
        }
        .frame(maxHeight: 400)
    }

    private func hero(_ status: StatusReport) -> some View {
        let upToDate = status.pendingCount == 0

        return HStack(spacing: 10) {
            Image(systemName: upToDate ? "checkmark.seal.fill" : "arrow.down.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(upToDate ? Color.green : Brand.forge)

            VStack(alignment: .leading, spacing: 1) {
                Text(upToDate ? "Up to date" : "\(Format.count(status.pendingCount, "update")) ready")
                    .font(.system(size: 14, weight: .semibold))

                Text(upToDate ? "No pending updates." : names(status))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()
        }
        .padding(11)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 11))
    }

    private func metrics(_ status: StatusReport) -> some View {
        HStack(spacing: 7) {
            MenuMetric(label: "Pending", value: "\(status.pendingCount)")
            MenuMetric(label: "Deferrals", value: "\(status.deferralsLeft)")
            MenuMetric(label: "Last run", value: Format.relative(status.lastRun))
        }
    }

    @ViewBuilder
    private func nextUp(_ status: StatusReport) -> some View {
        if !status.pendingUpdates.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Next up")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Spacer()

                    if status.pendingUpdates.count > 3 {
                        Button("View all", action: onShowUpdates)
                            .buttonStyle(.plain)
                            .font(.system(size: 9))
                            .foregroundStyle(Brand.forge)
                    }
                }

                ForEach(status.pendingUpdates.prefix(3)) { update in
                    updateRow(update)
                }
            }
        }
    }

    private func updateRow(_ update: PendingUpdate) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(update.app)
                .font(.system(size: 11, weight: .medium))

            HStack(spacing: 5) {
                Text(versionLine(update))
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)

                if update.deferralsLeft > 0 {
                    Text("· \(update.deferralsLeft) deferrals")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
    }

    private func lastRun(_ run: RunSummary) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Format.outcomeColor(run.outcome))
                .frame(width: 6, height: 6)

            Text("Last run \(Format.relative(run.at))")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)

            Text("· \(run.installed) installed")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)

            if run.failed > 0 {
                Text("· \(run.failed) failed")
                    .font(.system(size: 9))
                    .foregroundStyle(.red)
            }

            Spacer()
        }
    }

    private func errorCard(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("patch-engine needs attention", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.orange)

            Text(error)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            Text("Check the engine path in Settings.")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 9))
    }

    private func names(_ status: StatusReport) -> String {
        let apps = status.pendingUpdates.prefix(3).map(\.app)
        let remaining = status.pendingUpdates.count - apps.count
        let suffix = remaining > 0 ? " and \(remaining) more" : ""

        return apps.joined(separator: ", ") + suffix
    }

    private func versionLine(_ update: PendingUpdate) -> String {
        let installed = update.installedVersion ?? "not installed"
        let latest = update.latestVersion ?? "unknown"

        return "\(installed) → \(latest)"
    }
}
