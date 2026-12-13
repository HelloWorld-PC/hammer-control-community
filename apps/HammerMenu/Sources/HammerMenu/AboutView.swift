import AppKit
import HammerMenuCore
import SwiftUI

struct AboutView: View {
    let onClose: () -> Void
    let onOpenChangelog: () -> Void
    let edition: Edition
    let licenseState: LicenseState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Back")

                Text("About")
                    .font(.system(size: 13, weight: .semibold))

                Spacer()
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 9)

            DividerLine()

            ScrollView {
                VStack(spacing: 16) {
                    appIcon

                    VStack(spacing: 4) {
                        Text(Brand.name)
                            .font(.system(size: 18, weight: .semibold))

                        Text(Brand.tagline)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        Button {
                            onOpenChangelog()
                        } label: {
                            HStack(spacing: 4) {
                                Text("Version \(Brand.version) (\(Brand.build))")
                                    .font(.system(size: 10))
                                    .monospacedDigit()

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 8, weight: .semibold))
                            }
                            .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .help("View the changelog")

                        editionBadge
                    }

                    Text("The local menu for the open patch engine. Status, updates and diagnostics stay on this Mac; only the Dashboard action opens the control plane.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 320)

                    VStack(spacing: 7) {
                        button("Changelog", action: onOpenChangelog)
                        link("Choose your persona", Brand.personas)
                        link("Documentation", Brand.docs)
                        link("API reference", Brand.apiDocs)
                        link("Engine reference", Brand.engineDocs)
                        link("Install guide", Brand.installGuide)
                        link("Source code", Brand.source)
                        link("Privacy", Brand.privacy)
                        link("Support", Brand.support)
                    }
                    .frame(maxWidth: 280)

                    Spacer(minLength: 4)

                    Text("\(Brand.copyright). The engine is open source under MIT or Apache-2.0.")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 300)
                }
                .padding(.horizontal, Layout.horizontal)
                .padding(.vertical, 22)
            }
        }
    }

    private var editionBadge: some View {
        VStack(spacing: 2) {
            Text(edition == .enterprise ? "Enterprise edition" : "Community edition")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(edition == .enterprise ? Brand.forge : .secondary)

            switch licenseState {
            case .licensed(let license):
                Text("Licensed to \(license.organization)")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            case .missing:
                Text("License required")
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            case .invalid:
                Text("License invalid")
                    .font(.system(size: 9))
                    .foregroundStyle(.red)
            case .community:
                EmptyView()
            }
        }
    }

    private var appIcon: some View {
        Group {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 72, height: 72)
            } else {
                BrandMark(size: 64)
            }
        }
        .accessibilityHidden(true)
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 11))

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    private func link(_ title: String, _ url: URL) -> some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            HStack {
                Text(title)
                    .font(.system(size: 11))

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

#Preview("About") {
    AboutView(
        onClose: {},
        onOpenChangelog: {},
        edition: .community,
        licenseState: .community
    )
}
