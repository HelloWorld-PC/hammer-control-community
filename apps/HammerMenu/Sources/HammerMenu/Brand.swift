import AppKit
import HammerMenuCore
import SwiftUI

enum Brand {
    static let name = "Hammer Control"
    static let shortName = "Hammer"
    static let productName = "Hammer Control"

    static var displayName: String {
        #if ENTERPRISE
            return "Hammer Control Enterprise"
        #else
            return "Hammer Control"
        #endif
    }

    static var editionName: String {
        #if ENTERPRISE
            return "Enterprise"
        #else
            return "Community"
        #endif
    }

    static var edition: Edition {
        #if ENTERPRISE
            return .enterprise
        #else
            return .community
        #endif
    }

    static var tagline: String {
        #if ENTERPRISE
            return "Fleet patching, exposure and evidence"
        #else
            return "Local Mac patching. Open source."
        #endif
    }

    static var versionLabel: String {
        "\(version) (\(editionName.lowercased()))"
    }

    static let company = "HelloWorld PC"
    static let copyright = "© 2026 HelloWorld PC"

    static let forge = Color(red: 0.918, green: 0.345, blue: 0.047)
    static let forgeDeep = Color(red: 0.780, green: 0.263, blue: 0.020)

    static let website = URL(string: "https://hammercontrol.com")!
    static let enterprise = URL(string: "https://hammercontrol.com/product/")!
    static let docs = URL(string: "https://hammercontrol.com/docs/")!
    static let engineDocs = URL(string: "https://helloworld-pc.github.io/hammer-control-community/")!
    static let apiDocs = URL(string: "https://hammercontrol.com/api-docs/")!
    static let personas = URL(
        string: "https://hammercontrol.com/docs/personas/overview/"
    )!
    static let installGuide = URL(
        string: "https://hammercontrol.com/docs/getting-started/mac-app/"
    )!
    static let releases = URL(string: "https://github.com/HelloWorld-PC/hammer-control-community/releases")!
    static let privacy = URL(string: "https://hammercontrol.com/privacy")!
    static let support = URL(string: "https://hammercontrol.com/contact")!
    static let source = URL(string: "https://github.com/HelloWorld-PC/hammer-control-community")!

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? version
    }

    /// A monochrome template image for the menu bar. AppKit tints it for the
    /// current menu bar appearance and accessibility settings.
    static let menuBarImage: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else {
                return false
            }

            context.setFillColor(NSColor.black.cgColor)
            let path = HammerMark().path(in: CGRect(origin: .zero, size: rect.size))
            context.addPath(path.cgPath)
            context.fillPath()

            return true
        }
        image.isTemplate = true
        return image
    }()
}

/// The Hammer Control mark from the product site, drawn as a vector so the
/// menu bar app uses the same logo at every size.
struct HammerMark: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 32
        let originX = rect.midX - 16 * scale
        let originY = rect.midY - 16 * scale

        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: originX + x * scale, y: originY + y * scale)
        }

        var path = Path()
        path.move(to: point(4.4, 7.2))
        path.addLine(to: point(27.6, 7.2))
        path.addLine(to: point(23.6, 14.2))
        path.addLine(to: point(18.5, 14.2))
        path.addLine(to: point(18.5, 18.4))
        path.addLine(to: point(22.8, 18.4))
        path.addLine(to: point(22.8, 21.7))
        path.addLine(to: point(9.2, 21.7))
        path.addLine(to: point(9.2, 18.4))
        path.addLine(to: point(13.5, 18.4))
        path.addLine(to: point(13.5, 14.2))
        path.addLine(to: point(8.5, 14.2))
        path.closeSubpath()

        path.addRect(
            CGRect(
                x: originX + 7.6 * scale,
                y: originY + 23.8 * scale,
                width: 16.8 * scale,
                height: 3.4 * scale
            )
        )

        return path
    }
}

struct BrandMark: View {
    var size: CGFloat = 26
    var color: Color = Brand.forge

    var body: some View {
        HammerMark()
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct BrandLockup: View {
    var subtitle: String?
    var size: CGFloat = 28
    var edition: Edition?

    var body: some View {
        HStack(spacing: 11) {
            BrandMark(size: size)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    Text(Brand.productName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)

                    if let edition {
                        EditionPill(edition: edition, compact: true)
                    }
                }

                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
