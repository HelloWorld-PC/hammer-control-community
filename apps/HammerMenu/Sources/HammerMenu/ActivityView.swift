import HammerMenuCore
import SwiftUI

struct ActivityView: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let status = model.status, !status.recentRuns.isEmpty || !status.appHistory.isEmpty {
                    if !status.recentRuns.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            SectionHeader(title: "Recent runs")

                            ForEach(status.recentRuns.reversed()) { run in
                                runRow(run)
                            }
                        }
                    }

                    if !status.appHistory.isEmpty {
                        appHistory(status.appHistory)
                    }
                } else {
                    EmptyStatePanel(
                        icon: "clock.arrow.circlepath",
                        title: "No activity yet",
                        message: "Run a check or install an update. Every run and per-app outcome lands here.",
                        facts: [
                            EmptyStateFact(
                                icon: "checkmark.circle",
                                label: "Last check",
                                value: Format.timestamp(epoch: model.status?.lastCheck)
                            ),
                            EmptyStateFact(
                                icon: "shippingbox",
                                label: "Engine",
                                value: model.status.map { "v\($0.engineVersion)" } ?? "Unknown"
                            ),
                            EmptyStateFact(
                                icon: "arrow.down.circle",
                                label: "Pending",
                                value: "\(model.status?.pendingCount ?? 0)"
                            ),
                        ],
                        actionTitle: "Check now",
                        action: { Task { await model.checkNow() } },
                        actionLoading: model.loading
                    )
                }
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func runRow(_ run: RunSummary) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: StatusStyle.icon(for: run.outcome))
                .font(.system(size: 13))
                .foregroundStyle(StatusStyle.color(for: run.outcome))
                .padding(.top, 1)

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
        .padding(10)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
    }

    private func appHistory(_ history: [AppHistory]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionHeader(title: "App history")

            ForEach(history) { app in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(app.entries.suffix(4).reversed()) { entry in
                            HStack(alignment: .top, spacing: 7) {
                                Circle()
                                    .fill(StatusStyle.color(for: entry.outcome))
                                    .frame(width: 5, height: 5)
                                    .padding(.top, 4)

                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(Format.outcomeLabel(entry.outcome))
                                            .font(.system(size: 10, weight: .medium))

                                        if let version = entry.version {
                                            Text(version)
                                                .font(.system(size: 9))
                                                .foregroundStyle(.tertiary)
                                                .monospacedDigit()
                                        }

                                        Spacer()

                                        Text(Format.timestamp(epoch: entry.at))
                                            .font(.system(size: 9))
                                            .foregroundStyle(.tertiary)
                                    }

                                    if let detail = entry.detail, !detail.isEmpty {
                                        Text(detail)
                                            .font(.system(size: 9))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, 5)
                    .padding(.leading, 2)
                } label: {
                    HStack {
                        Text(app.app)
                            .font(.system(size: 11, weight: .medium))

                        Spacer()

                        Text(Format.count(app.entries.count, "run"))
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}

#Preview("Activity") {
    ActivityView(model: .preview())
}
