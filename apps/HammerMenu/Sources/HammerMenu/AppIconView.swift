import SwiftUI

/// Rounded app-icon tile used by the update, overview, detail and MDM lists.
///
/// The catalog logo arrives as a signed https URL. While it loads, or when the
/// app has no logo, the tile shows the supplied symbol.
struct AppIconView: View {
    let url: String?
    var size: CGFloat = 30
    var fallback: String = "app.dashed"

    private var cornerRadius: CGFloat {
        max(6, size * 0.24)
    }

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.primary.opacity(0.06))
            .frame(width: size, height: size)
            .overlay {
                if let value = url, let remote = URL(string: value) {
                    AsyncImage(url: remote) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFit()
                                .padding(size * 0.12)
                        default:
                            placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
    }

    private var placeholder: some View {
        Image(systemName: fallback)
            .font(.system(size: size * 0.4))
            .foregroundStyle(.secondary)
    }
}
