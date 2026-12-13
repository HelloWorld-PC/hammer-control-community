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

                EditionPill(edition: Brand.edition, compact: true)

                Spacer()

                Text("v\(Brand.versionLabel)")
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
                Text("Version \(Brand.versionLabel) (\(Brand.build))")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()

                Spacer()

                if Brand.edition == .community {
                    Button {
                        NSWorkspace.shared.open(Brand.releases)
                    } label: {
                        Label("Open releases", systemImage: "arrow.up.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Text("Enterprise releases are delivered by your administrator.")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 9)
        }
    }
}

#Preview("Changelog") {
    ChangelogView(onClose: {})
}
