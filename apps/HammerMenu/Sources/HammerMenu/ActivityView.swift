import SwiftUI

struct ActivityView: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let status = model.status, !status.recentRuns.isEmpty {
                    ForEach(Array(status.recentRuns.enumerated()), id: \.offset) { _, run in
                        row(run)
                    }
                } else {
                    MenuEmptyState(
                        icon: "clock",
                        title: "No runs yet",
                        message: "Run an update to start the history."
                    )
                }
            }
            .padding(14)
        }
        .frame(maxHeight: 400)
    }

    private func row(_ run: RunSummary) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Circle()
                .fill(Format.outcomeColor(run.outcome))
                .frame(width: 6, height: 6)
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(Format.outcomeLabel(run.outcome))
                        .font(.system(size: 11, weight: .medium))

                    Spacer()

                    Text(Format.relative(run.at))
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }

                Text("\(run.installed) installed · \(run.failed) failed")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)

                if let detail = run.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
    }
}
