import SwiftUI

struct UpdatesView: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let status = model.status, !status.pendingUpdates.isEmpty {
                    Text(Format.count(status.pendingCount, "app") + " to update")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)

                    ForEach(status.pendingUpdates) { update in
                        row(update)
                    }
                } else {
                    MenuEmptyState(
                        icon: "checkmark.circle",
                        title: "Nothing to install",
                        message: "Every managed app is on an approved version."
                    )
                }
            }
            .padding(14)
        }
        .frame(maxHeight: 400)
    }

    private func row(_ update: PendingUpdate) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(update.app)
                    .font(.system(size: 11, weight: .medium))

                Spacer()

                if update.deferralsLeft > 0 {
                    Text("\(update.deferralsLeft) deferrals")
                        .font(.system(size: 8))
                        .foregroundStyle(.tertiary)
                }
            }

            Text("\(update.installedVersion ?? "not installed") → \(update.latestVersion ?? "unknown")")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
    }
}
