#if ENTERPRISE
import SwiftUI

struct EnterpriseUpdateView: View {
    @ObservedObject var model: StatusModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Software Update")
                    .font(.system(size: 22, weight: .semibold))

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            if let release = model.latestEnterpriseRelease {
                HStack(alignment: .top, spacing: 44) {
                    metric("Current version", Brand.version)
                    metric("New version", release.version)
                    metric("Download size", sizeLabel(release.size))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("What's new")
                        .font(.system(size: 14, weight: .semibold))

                    ScrollView {
                        MarkdownText(
                            markdown: release.notes?.isEmpty == false
                                ? release.notes!
                                : "A new Enterprise build is available."
                        )
                    }
                    .frame(maxHeight: 230)
                }

                if let url = release.releaseURL.flatMap(URL.init(string:)) {
                    Link(destination: url) {
                        HStack(spacing: 4) {
                            Text("Release notes")
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Brand.forge)
                    }
                }
            } else {
                Text("The control plane has not returned a release yet.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if model.installingUpdate, let progress = model.enterpriseUpdateProgress {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Downloading update")
                            .font(.system(size: 12, weight: .medium))

                        Spacer()

                        Text("\(Int(progress * 100))%")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Brand.forge)
                    }

                    ProgressView(value: progress)
                        .tint(Brand.forge)
                        .animation(.easeInOut(duration: 0.25), value: progress)
                }
            } else if let message = model.updateInstallMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(
                        systemName: message.hasPrefix("Update failed")
                            ? "exclamationmark.triangle.fill"
                            : "checkmark.circle.fill"
                    )
                    .foregroundStyle(
                        message.hasPrefix("Update failed") ? Brand.forge : .green
                    )

                    Text(message)
                        .foregroundStyle(
                            message.hasPrefix("Update failed") ? Brand.forge : .secondary
                        )
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 12))
            } else {
                Text("A new version is available for download.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()

                Button("Download update") {
                    model.downloadLatestEnterprise()
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .disabled(model.installingUpdate)
            }
        }
        .padding(24)
        .frame(width: 720, height: 560)
        .overlay(alignment: .topTrailing) {
            Circle()
                .fill(Brand.forge.opacity(0.10))
                .frame(width: 260, height: 260)
                .blur(radius: 70)
                .offset(x: 90, y: -100)
                .allowsHitTesting(false)
        }
        .animation(.easeInOut(duration: 0.25), value: model.installingUpdate)
        .animation(.easeInOut(duration: 0.25), value: model.updateInstallMessage)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
        }
    }

    private func sizeLabel(_ bytes: Int?) -> String {
        guard let bytes, bytes > 0 else {
            return "Unknown"
        }

        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
#endif
