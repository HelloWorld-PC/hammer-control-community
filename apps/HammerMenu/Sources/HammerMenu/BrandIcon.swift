import AppKit
import SwiftUI

/// The product mark for a cleanup category. SVGs are kept in the app bundle so
/// tools stay recognisable; SF Symbols cover categories without a brand.
struct BrandIcon: View {
    let slug: String?
    let fallback: String
    let size: CGFloat
    var tint: Color = Brand.forge

    var body: some View {
        if let slug, let image = BrandIconLoader.image(slug) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(tint)
        } else {
            Image(systemName: fallback)
                .font(.system(size: size * 0.68))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
        }
    }
}

enum BrandIconLoader {
    private static var cache: [String: NSImage] = [:]

    /// These marks are single-colour, so let SwiftUI tint them with the forge
    /// accent instead of rendering black on a dark background.
    private static let templateSlugs: Set<String> = ["rust", "jetbrains", "opencode", "broom", "pressure-washer", "spy"]

    static func image(_ slug: String) -> NSImage? {
        if let cached = cache[slug] {
            return cached
        }

        guard let url = url(for: slug), let image = NSImage(contentsOf: url) else {
            return nil
        }

        if templateSlugs.contains(slug) {
            image.isTemplate = true
        }

        cache[slug] = image

        return image
    }

    private static func url(for slug: String) -> URL? {
        if let url = Bundle.main.url(
            forResource: slug,
            withExtension: "svg",
            subdirectory: "BrandLogos"
        ) {
            return url
        }

        #if DEBUG
            // `swift run` has no assembled app bundle, so read the source copy.
            let dev = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/BrandLogos/\(slug).svg")

            if FileManager.default.fileExists(atPath: dev.path) {
                return dev
            }
        #endif

        return nil
    }
}
