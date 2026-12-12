import AppKit
import HammerMenuCore
import SwiftUI

struct AppDetailView: View {
    @ObservedObject var model: StatusModel
    let update: PendingUpdate

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            DividerLine()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    versions
                    policy
                    actions
                    history
                }
                .padding(.horizontal, Layout.horizontal)
                .padding(.vertical, 14)
            }
        }
        .frame(width: 400)
        .frame(minHeight: 360, maxHeight: 520)
    }

    private var header: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Brand.forge.opacity(0.12))
                .frame(width: 38, height: 38)
                .overlay(
                    Image(systemName: "app.dashed")
                        .font(.system(size: 16))
                        .foregroundStyle(Brand.forge)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(update.app)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)

                Text(update.appId)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Close")
        }
        .padding(.horizontal, Layout.horizontal)
        .padding(.vertical, 11)
    }

    private var versions: some View {
        HStack(spacing: 8) {
            MetricCard(
                label: "Installed",
                value: Format.version(update.installedVersion),
                detail: "current",
                tint: .primary
            )
            MetricCard(
                label: "Approved",
                value: Format.version(update.latestVersion),
                detail: "catalog",
                tint: Brand.forge
            )
        }
    }

    private var policy: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Deferrals left")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text("\(update.deferralsLeft)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }

                if let until = update.deferUntil {
                    DividerLine()

                    HStack {
                        Text("Deferred until")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        Spacer()

                        Text(Format.relative(until))
                            .font(.system(size: 11))
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if model.running {
            Card {
                HStack(spacing: 9) {
                    ProgressView()
                        .controlSize(.small)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Updating \(update.app)…")
                            .font(.system(size: 11, weight: .medium))

                        if let started = model.runStartedAt {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text(Format.elapsed(since: started, now: context.date))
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
            }
        } else {
            HStack(spacing: 8) {
                Button {
                    model.runAppUpdate(appId: update.appId, appName: update.app)
                } label: {
                    Label(deferred ? "Deferred" : "Update this app", systemImage: deferred ? "clock" : "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(Brand.forge)
                .controlSize(.regular)
                .disabled(deferred)

                Menu {
                    ForEach(DeferPeriod.allCases) { period in
                        Button(period.label) {
                            model.deferUpdates(appId: update.appId, period: period)
                        }
                    }
                } label: {
                    Label("Defer", systemImage: "clock.arrow.circlepath")
                }
                .menuStyle(.borderedButton)
                .controlSize(.regular)
                .disabled(deferred || update.deferralsLeft == 0)

                Button {
                    copyDetails()
                } label: {
                    Label("Copy details", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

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

            if deferred, let until = update.deferUntil {
                Text("Deferred \(Format.relative(until)).")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            } else if update.deferralsLeft == 0 {
                Text("No deferrals left for this update.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var history: some View {
        if let appHistory = model.status?.appHistory.first(where: { $0.appId == update.appId }),
           !appHistory.entries.isEmpty
        {
            VStack(alignment: .leading, spacing: 7) {
                SectionHeader(title: "History")

                ForEach(Array(appHistory.entries.suffix(5).reversed())) { entry in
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

                                Text(Format.relative(entry.at))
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
        }
    }

    private var deferred: Bool {
        guard let until = update.deferUntil else {
            return false
        }

        return until > Int(Date().timeIntervalSince1970)
    }

    private func copyDetails() {
        let text = """
        \(update.app) (\(update.appId))
        Installed: \(Format.version(update.installedVersion))
        Approved: \(Format.version(update.latestVersion))
        Deferrals left: \(update.deferralsLeft)
        Deferred until: \(update.deferUntil.map { ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval($0))) } ?? "not deferred")
        """

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

#Preview("App detail") {
    AppDetailView(model: .preview(), update: PreviewData.status.pendingUpdates[0])
}
