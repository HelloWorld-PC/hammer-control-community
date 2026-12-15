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

                    Text(
                        release.notes?.isEmpty == false
                            ? release.notes!
                            : "A new Enterprise build is available."
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                if let url = release.releaseURL.flatMap(URL.init(string:)) {
                    Link("Release notes", destination: url)
                        .font(.system(size: 12))
                }
            } else {
                Text("The control plane has not returned a release yet.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if model.installingUpdate, let progress = model.enterpriseUpdateProgress {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Downloading update (\(Int(progress * 100))%)")
                        .font(.system(size: 12, weight: .medium))

                    ProgressView(value: progress)
                }
            } else {
                Text(model.updateInstallMessage ?? "A new version is available for download.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()

                Button("Download update") {
                    model.downloadLatestEnterprise()
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.installingUpdate)
            }
        }
        .padding(24)
        .frame(width: 720, height: 520)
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
