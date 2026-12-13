import AppKit
import SwiftUI

struct ChangelogView: View {
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Back")

                Text("Changelog")
                    .font(.system(size: 13, weight: .semibold))

                Spacer()

                Text("v\(Brand.version)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 9)

            DividerLine()

            ScrollView {
                Text(ReleaseNotes.bundled)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Layout.horizontal)
                    .padding(.vertical, 14)
            }

            DividerLine()

            HStack {
                Text("Version \(Brand.version) (\(Brand.build))")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()

                Spacer()

                Button {
                    NSWorkspace.shared.open(Brand.releases)
                } label: {
                    Label("Open releases", systemImage: "arrow.up.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 9)
        }
    }
}

#Preview("Changelog") {
    ChangelogView(onClose: {})
}
