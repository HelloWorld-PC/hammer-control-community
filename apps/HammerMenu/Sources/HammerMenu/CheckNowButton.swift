import SwiftUI

/// A Check now action that shows a spinner for the whole check, not only for
/// the instant the button is pressed.
struct CheckNowButton: View {
    enum Kind {
        case bordered
        case plain
        case primary
    }

    @ObservedObject var model: StatusModel
    var kind: Kind = .bordered
    var size: ControlSize = .regular
    var title: String = "Check now"
    var busyTitle: String = "Checking…"
    var action: (() async -> Void)?

    @State private var running = false

    private var busy: Bool {
        running || model.loading || model.checkingPosture
    }

    var body: some View {
        Button {
            guard !busy else {
                return
            }

            running = true

            Task {
                defer { running = false }

                if let action {
                    await action()
                } else {
                    await model.checkNow()
                }
            }
        } label: {
            HStack(spacing: 6) {
                if busy {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }

                Text(busy ? busyTitle : title)
                    .font(.system(size: size == .small ? 10 : 12, weight: .medium))
            }
        }
        .modifier(CheckNowButtonStyle(kind: kind))
        .controlSize(size)
        .disabled(busy)
    }
}

private struct CheckNowButtonStyle: ViewModifier {
    let kind: CheckNowButton.Kind

    func body(content: Content) -> some View {
        switch kind {
        case .bordered:
            content.buttonStyle(.bordered)
        case .plain:
            content
                .buttonStyle(.plain)
                .foregroundStyle(Brand.forge)
        case .primary:
            content.buttonStyle(PrimaryActionButtonStyle())
        }
    }
}
