import HammerMenuCore
import SwiftUI

enum Motion {
    static let snappy = Animation.spring(response: 0.32, dampingFraction: 0.82)
    static let gentle = Animation.easeInOut(duration: 0.22)
    static let badge = Animation.spring(response: 0.28, dampingFraction: 0.58)
    static let route = Animation.easeInOut(duration: 0.18)
}

enum Layout {
    static let width: CGFloat = 430
    static let pageWidth: CGFloat = 720
    static let horizontal: CGFloat = 16
    static let sectionSpacing: CGFloat = 14
    static let cardRadius: CGFloat = 12
}

enum StatusStyle {
    static func color(for outcome: String) -> Color {
        switch outcome.lowercased() {
        case "installed", "updated", "success", "ok":
            return .green
        case "failed", "error":
            return .red
        case "deferred", "skipped", "partial", "no_updates":
            return .orange
        default:
            return .secondary
        }
    }

    static func icon(for outcome: String) -> String {
        switch outcome.lowercased() {
        case "installed", "updated", "success", "ok":
            return "checkmark.circle.fill"
        case "failed", "error":
            return "exclamationmark.octagon.fill"
        case "deferred", "skipped", "partial":
            return "clock.badge.exclamationmark"
        default:
            return "circle.fill"
        }
    }
}

struct PanelBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(nsColor: .windowBackgroundColor), Color.black.opacity(0.22)]
                    : [Color(red: 0.992, green: 0.988, blue: 0.976), Color(red: 0.961, green: 0.949, blue: 0.921)],
                startPoint: .top,
                endPoint: .bottom
            )

            RadialGradient(
                colors: [Brand.forge.opacity(colorScheme == .dark ? 0.14 : 0.08), .clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 720
            )
        }
        .ignoresSafeArea()
    }
}

struct Card<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    private let padding: CGFloat
    @ViewBuilder private let content: Content

    init(padding: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(nsColor: .controlBackgroundColor)
                                    .opacity(colorScheme == .dark ? 0.62 : 0.90),
                                Color(nsColor: .controlBackgroundColor)
                                    .opacity(colorScheme == .dark ? 0.40 : 0.66),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.16 : 0.62),
                                Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.05),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
            )
            .shadow(
                color: .black.opacity(colorScheme == .dark ? 0.16 : 0.04),
                radius: 12,
                y: 4
            )
            .cardHover()
    }
}

struct CardHover: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering && !reduceMotion ? 1.006 : 1)
            .shadow(
                color: .black.opacity(hovering && !reduceMotion ? 0.10 : 0),
                radius: 10,
                y: 3
            )
            .animation(Motion.gentle, value: hovering)
            .onHover { hovering = $0 }
    }
}

struct HoverHighlight: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    var radius: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .background(
                hovering ? Color.primary.opacity(0.045) : Color.clear,
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
            .animation(reduceMotion ? nil : Motion.gentle, value: hovering)
            .onHover { hovering = $0 }
    }
}

extension View {
    func cardHover() -> some View {
        modifier(CardHover())
    }

    func hoverHighlight(radius: CGFloat = 8) -> some View {
        modifier(HoverHighlight(radius: radius))
    }
}

struct SectionHeader: View {
    let title: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(0.4)

            Spacer()

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Brand.forge)
            }
        }
    }
}

struct MetricCard: View {
    let label: String
    let value: String
    var detail: String?
    var tint: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            if let detail {
                Text(detail)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
    }
}

struct StatusPill: View {
    let label: String
    let color: Color
    var icon: String?

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 8, weight: .bold))
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 5, height: 5)
            }

            Text(label)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.18)))
    }
}

struct IconButton: View {
    let systemName: String
    let help: String
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .background(Color.primary.opacity(0.05), in: Circle())
        .disabled(disabled)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct EmptyStateFact: Identifiable {
    let id = UUID()
    let icon: String
    let label: String
    let value: String
}

/// A richer empty state for the wide Enterprise tabs: a soft icon aura, a
/// short explanation, dashboard-style facts and an optional action.
struct EmptyStatePanel: View {
    let icon: String
    let title: String
    let message: String
    var facts: [EmptyStateFact] = []
    var actionTitle: String?
    var action: (() -> Void)?
    var actionLoading = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Brand.forge.opacity(0.28), Brand.forge.opacity(0.02)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 108, height: 108)
                    .blur(radius: 20)

                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .frame(width: 56, height: 56)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10))
                    )
                    .overlay(
                        Image(systemName: icon)
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(Brand.forge)
                    )
            }
            .scaleEffect(appeared && !reduceMotion ? 1 : 0.92)
            .opacity(appeared ? 1 : 0)

            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))

                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !facts.isEmpty {
                HStack(spacing: 9) {
                    ForEach(facts) { fact in
                        VStack(alignment: .leading, spacing: 3) {
                            Label(fact.label, systemImage: fact.icon)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)

                            Text(fact.value)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color.primary.opacity(0.035))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.06))
                        )
                    }
                }
                .frame(maxWidth: 560)
            }

            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 6) {
                        if actionLoading {
                            ProgressView()
                                .controlSize(.small)
                        }

                        Text(actionLoading ? "Checking…" : actionTitle)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 6)
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .controlSize(.small)
                .disabled(actionLoading)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .padding(.horizontal, 18)
        .onAppear {
            withAnimation(reduceMotion ? nil : Motion.gentle) {
                appeared = true
            }
        }
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.tertiary)

            Text(title)
                .font(.system(size: 13, weight: .semibold))

            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 18)
    }
}

struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?
    var secondaryTitle: String?
    var secondary: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)

                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                if let retry {
                    Button("Try again", action: retry)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                if let secondaryTitle, let secondary {
                    Button(secondaryTitle, action: secondary)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Brand.forge)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.orange.opacity(0.18))
        )
    }
}

struct DividerLine: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.07))
            .frame(height: 1)
    }
}

struct LicenseBanner: View {
    let state: LicenseState
    let onOpenSupport: () -> Void

    var body: some View {
        switch state {
        case .missing:
            banner(
                title: "Enterprise license required",
                message: "This build is for paying customers. Ask your administrator to deploy the enterprise license in the managed profile.",
                color: .orange
            )
        case .invalid(let message):
            banner(
                title: "Enterprise license invalid",
                message: message,
                color: .red
            )
        default:
            EmptyView()
        }
    }

    private func banner(title: String, message: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(color)

                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }

            Text(message)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button("Contact support") {
                onOpenSupport()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(color.opacity(0.18))
        )
    }
}

/// Primary action uses the same vivid forge orange as the brand mark and links.
/// The system `.borderedProminent` tint adds a muted gradient on macOS.
struct PrimaryActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Brand.forge.opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.42))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
