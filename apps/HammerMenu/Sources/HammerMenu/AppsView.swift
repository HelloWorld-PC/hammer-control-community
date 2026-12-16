import HammerMenuCore
import SwiftUI

struct AppsView: View {
    @ObservedObject var model: StatusModel
    @State private var filter: AppFilter = .all

    enum AppFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case hammer = "Hammer"
        case jamf = "Jamf"
        case appStore = "App Store"

        var id: String { rawValue }

        func matches(_ app: AppSummary) -> Bool {
            switch self {
            case .all: return true
            case .hammer: return app.manager == "hammer"
            case .jamf: return app.manager == "jamf"
            case .appStore: return app.manager == "app_store"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                if let status = model.status {
                    if status.apps.isEmpty {
                        EmptyStatePanel(
                            icon: "square.stack.3d.up",
                            title: "No apps yet",
                            message: "Run a check to load the catalog. Every app Hammer knows about appears here, with the manager that owns it.",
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
                        filterBar(status)

                        ForEach(status.apps.filter(filter.matches)) { app in
                            row(app)
                        }

                        Text("Hammer owns the apps it manages. Jamf, the App Store and softwareupdate own the rest.")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    EmptyStateView(
                        icon: "square.stack.3d.up",
                        title: "Nothing to show",
                        message: "App information appears after the first status check."
                    )
                }
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func filterBar(_ status: StatusReport) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Apps")
                .font(.system(size: 12, weight: .semibold))

            Spacer()

            Picker("Filter", selection: $filter) {
                ForEach(AppFilter.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()

            Text(Format.count(status.apps.count, "app"))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    private func row(_ app: AppSummary) -> some View {
        HStack(spacing: 10) {
            AppIconView(url: app.logoUrl, size: 30, fallback: "shippingbox")

            VStack(alignment: .leading, spacing: 2) {
                Text(app.app)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)

                Text(versionLine(app))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 0)

            StatusPill(
                label: managerLabel(app.manager),
                color: managerColor(app.manager),
                icon: "building.2"
            )
            StatusPill(label: statusLabel(app.status), color: statusColor(app.status))
        }
        .padding(10)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
    }

    private func versionLine(_ app: AppSummary) -> String {
        if app.status == "not_installed" {
            return "Not installed"
        }

        let installed = Format.version(app.installedVersion)

        if let latest = app.latestVersion, latest != app.installedVersion {
            return "\(installed) → \(latest)"
        }

        return installed
    }

    private func managerLabel(_ manager: String) -> String {
        switch manager {
        case "hammer": return "Hammer"
        case "jamf": return "Jamf"
        case "app_store": return "App Store"
        case "softwareupdate": return "Software Update"
        default: return manager.capitalized
        }
    }

    private func managerColor(_ manager: String) -> Color {
        switch manager {
        case "hammer": return Brand.forge
        case "app_store": return .blue
        default: return .secondary
        }
    }

    private func statusLabel(_ status: String) -> String {
        switch status {
        case "up_to_date": return "Up to date"
        case "update_available": return "Update"
        case "not_installed": return "Not installed"
        case "failed": return "Failed"
        default: return status.capitalized
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "up_to_date": return .green
        case "update_available": return Brand.forge
        case "failed": return .red
        default: return .secondary
        }
    }
}

#Preview("Apps") {
    AppsView(model: .preview())
}
