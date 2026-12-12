import AppKit
import SwiftUI

struct ReleaseNotesView: View {
    let title: String
    let version: String
    let notes: String
    let url: URL?
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Close")

                Text(title)
                    .font(.system(size: 13, weight: .semibold))

                Spacer()

                Text(version)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 10)

            DividerLine()

            ScrollView {
                Text(notes)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Layout.horizontal)
                    .padding(.vertical, 14)
            }

            if let url {
                DividerLine()

                HStack {
                    Spacer()

                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("Open release", systemImage: "arrow.up.right")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.forge)
                    .controlSize(.small)
                }
                .padding(.horizontal, Layout.horizontal)
                .padding(.vertical, 9)
            }
        }
        .frame(width: 400, height: 460)
    }
}

enum ReleaseNotes {
    static var bundled: String {
        guard let url = Bundle.main.url(forResource: "RELEASE_NOTES", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else {
            return "Release notes are published with each release on GitHub."
        }

        return text
    }
}
