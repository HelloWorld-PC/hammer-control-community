import HammerMenuCore
import SwiftUI

struct AppsView: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                if let status = model.status {
                    if status.managedApps.isEmpty {
                        EmptyStateView(
                            icon: "checkmark.shield",
                            title: "No managed apps",
                            message: "Apps managed by Jamf or another MDM appear here separately from Hammer updates."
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
        .frame(minHeight: 260, maxHeight: 480)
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
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.06))
                .frame(width: 30, height: 30)
                .overlay(
                    Image(systemName: "shippingbox")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                )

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
