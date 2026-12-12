import AppKit
import SwiftUI

struct AboutView: View {
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            MenuSubHeader(title: "About", onBack: onBack)

            ScrollView {
                VStack(spacing: 8) {
                    BrandMark(size: 52)
                        .padding(.top, 8)

                    Text(Brand.name)
                        .font(.system(size: 17, weight: .semibold))

                    Text(Brand.tagline)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Text("Version \(Brand.version) (\(Brand.build))")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)

                    Divider()
                        .padding(.vertical, 4)

                    link("Website", Brand.website)
                    link("Documentation", Brand.docs)
                    link("Privacy", Brand.privacy)
                    link("Source", Brand.source)
                    link("Support", Brand.support)

                    Divider()
                        .padding(.vertical, 4)

                    Text(Brand.copyright)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)

                    Text("Licensed MIT OR Apache-2.0.")
                        .font(.system(size: 8))
                        .foregroundStyle(.tertiary)
                }
                .padding(14)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func link(_ label: String, _ url: URL) -> some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            HStack {
                Text(label)
                    .font(.system(size: 10))

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 8))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }
}
