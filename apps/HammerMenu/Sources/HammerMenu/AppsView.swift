import HammerMenuCore
import SwiftUI

struct AppsView: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                if let status = model.status {
                    if status.managedApps.isEmpty {
                        EmptyStatePanel(
                            icon: "checkmark.shield.fill",
                            title: "No MDM-managed apps",
                            message: "Apps owned by Jamf, the App Store or softwareupdate appear here and stay out of Hammer updates.",
                            facts: [
                                EmptyStateFact(
                                    icon: "arrow.down.circle",
                                    label: "Hammer updates",
                                    value: "\(status.pendingCount) pending"
                                ),
                                EmptyStateFact(
                                    icon: "building.2",
                                    label: "Managed elsewhere",
                                    value: "\(status.managedApps.count)"
                                ),
                                EmptyStateFact(
                                    icon: "shippingbox",
                                    label: "Catalog",
                                    value: status.catalog == nil ? "Not loaded" : "Signed"
                                ),
                            ],
                            actionTitle: "Check now",
                            action: { Task { await model.checkNow() } },
                            actionLoading: model.loading
                        )
                    } else {
                        header(status)

                        ForEach(status.managedApps) { app in
                            row(app)
                        }

                        Text("These apps are installed and updated by your MDM. Hammer Control does not change them.")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    EmptyStateView(
                        icon: "square.stack.3d.up",
                        title: "Nothing to show",
                        message: "Managed app information appears after the first status check."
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
            Text("Managed by your MDM")
                .font(.system(size: 12, weight: .semibold))

            Spacer()

            Text(Format.count(status.managedApps.count, "app"))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    private func row(_ app: ManagedApp) -> some View {
        HStack(spacing: 10) {
            AppIconView(url: app.logoUrl, size: 30, fallback: "shippingbox")

            VStack(alignment: .leading, spacing: 2) {
                Text(app.app)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)

                Text(Format.version(app.installedVersion))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 0)

            StatusPill(label: app.manager, color: .secondary, icon: "building.2")
        }
        .padding(10)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
    }
}

#Preview("Apps") {
    AppsView(model: .preview())
}
