import HammerMenuCore
import SwiftUI

/// A small, consistent edition marker for the popover, the enterprise window
/// and the About page. Community and Enterprise must be obvious at a glance.
struct EditionPill: View {
    let edition: Edition
    var compact = false

    var body: some View {
        Text(edition == .enterprise ? "Enterprise" : "Community")
            .font(.system(size: compact ? 9 : 10, weight: .semibold))
        .foregroundStyle(edition == .enterprise ? Brand.forge : .secondary)
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 2 : 3)
        .background(
            edition == .enterprise
                ? Brand.forge.opacity(0.12)
                : Color.primary.opacity(0.05),
            in: Capsule()
        )
        .overlay(
            Capsule().stroke(
                edition == .enterprise
                    ? Brand.forge.opacity(0.25)
                    : Color.primary.opacity(0.08),
                lineWidth: 0.5
            )
        )
    }
}
