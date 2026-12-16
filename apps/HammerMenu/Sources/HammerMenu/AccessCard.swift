import AppKit
import HammerMenuCore
import SwiftUI

/// Shown only when macOS privacy controls block a folder Utilities needs.
struct AccessCard: View {
    @State private var status: AccessStatus?

    var body: some View {
        Group {
            if let status, status.needsAttention {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "hand.raised.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Brand.forge)

                            Text("Limited file access")
                                .font(.system(size: 12, weight: .semibold))
                        }

                        Text(
                            "macOS blocked access to \(status.blockedFolders.joined(separator: ", ")). Cleanup, large files and uninstaller leftovers may be incomplete."
                        )
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                        if !status.fullDiskAccess {
                            Text("Full Disk Access is off. Grant it for the deepest cleanup and app leftovers.")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        HStack(spacing: 8) {
                            Button("Files & Folders") {
                                open("Privacy_FilesAndFolders")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("Full Disk Access") {
                                open("Privacy_AllFiles")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("Check again") {
                                refresh()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Brand.forge)
                        }
                    }
                }
            }
        }
        .task {
            if status == nil {
                refresh()
            }
        }
    }

    private func refresh() {
        Task {
            status = await Task.detached(priority: .utility) {
                AccessStatus.current()
            }.value
        }
    }

    private func open(_ pane: String) {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        ) else {
            return
        }

        NSWorkspace.shared.open(url)
    }
}
