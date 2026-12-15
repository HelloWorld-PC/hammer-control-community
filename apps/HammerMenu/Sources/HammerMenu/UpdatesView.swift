import HammerMenuCore
import SwiftUI

struct UpdatesView: View {
    @ObservedObject var model: StatusModel
    let onSelect: (PendingUpdate) -> Void
    @State private var query = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let status = model.status, !status.pendingUpdates.isEmpty {
                    header(status)

                    if status.pendingUpdates.count > 5 {
                        TextField("Filter apps", text: $query)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                    }

                    ForEach(filtered(status.pendingUpdates)) { update in
                        HStack(spacing: 4) {
                            Button {
                                onSelect(update)
                            } label: {
                                row(update)
                                    .hoverHighlight()
                            }
                            .buttonStyle(.plain)

                            Menu {
                                ForEach(DeferPeriod.allCases) { period in
                                    Button("Defer \(period.label)") {
                                        model.deferUpdates(appId: update.appId, period: period)
                                    }
                                    .disabled(
                                        model.running ||
                                            model.deferring ||
                                            update.deferralsLeft == 0 ||
                                            deferred(update)
                                    )
                                }
                            } label: {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 11, weight: .medium))
                                    .frame(width: 24, height: 24)
                            }
                            .menuStyle(.borderlessButton)
                            .help("Defer this update")
                            .disabled(
                                model.running ||
                                    model.deferring ||
                                    update.deferralsLeft == 0 ||
                                    deferred(update)
                            )
                        }
                    }

                    if filtered(status.pendingUpdates).isEmpty {
                        EmptyStateView(
                            icon: "magnifyingglass",
                            title: "No matching apps",
                            message: "Try a different name."
                        )
                    }
                } else {
                    EmptyStatePanel(
                        icon: "checkmark.seal.fill",
                        title: "Fleet is up to date",
                        message: "No managed app is waiting for an update. The next managed check runs on schedule.",
                        facts: [
                            EmptyStateFact(
                                icon: "clock",
                                label: "Next check",
                                value: Format.timestamp(epoch: model.status?.nextCheck)
                            ),
                            EmptyStateFact(
                                icon: "arrow.triangle.2.circlepath",
                                label: "Deferrals",
                                value: "\(model.status?.deferralsLeft ?? 0) left"
                            ),
                            EmptyStateFact(
                                icon: "shippingbox",
                                label: "Catalog",
                                value: model.status?.catalog == nil ? "Not loaded" : "Signed"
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

    private func header(_ status: StatusReport) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(Format.count(status.pendingUpdates.count, "app") + " ready")
                .font(.system(size: 12, weight: .semibold))

            Spacer()

            Text("\(status.deferralsLeft) deferrals left")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    private func filtered(_ updates: [PendingUpdate]) -> [PendingUpdate] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !term.isEmpty else {
            return updates
        }

        return updates.filter {
            $0.app.localizedCaseInsensitiveContains(term)
                || $0.appId.localizedCaseInsensitiveContains(term)
        }
    }

    private func deferred(_ update: PendingUpdate) -> Bool {
        guard let until = update.deferUntil else {
            return false
        }

        return until > Int(Date().timeIntervalSince1970)
    }

    private func row(_ update: PendingUpdate) -> some View {
        HStack(alignment: .top, spacing: 10) {
            AppIconView(url: update.logoUrl, size: 30, fallback: "app.dashed")

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(update.app)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if update.deferralsLeft > 0 {
                        StatusPill(
                            label: "\(update.deferralsLeft)",
                            color: .orange,
                            icon: "clock"
                        )
                        .help("\(update.deferralsLeft) deferrals remaining")
                    }
                }

                HStack(spacing: 5) {
                    Text(Format.version(update.installedVersion))
                        .foregroundStyle(.secondary)

                    Image(systemName: "arrow.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.tertiary)

                    Text(Format.version(update.latestVersion))
                        .foregroundStyle(.primary)
                }
                .font(.system(size: 10))
                .monospacedDigit()

                if let until = update.deferUntil {
                    Text("Deferred \(Format.timestamp(epoch: until))")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
        }
        .contentShape(Rectangle())
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
    }
}

#Preview("Updates") {
    UpdatesView(model: .preview(), onSelect: { _ in })
}
