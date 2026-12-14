import SwiftUI

/// A short-lived in-app confirmation for enterprise actions. The same action
/// also posts a system notification when notifications are enabled.
struct ToastView: View {
    let toast: AppToast
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            icon
                .frame(width: 16, height: 16)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title)
                    .font(.system(size: 12, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)

                if let detail = toast.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .frame(maxWidth: 380, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        switch toast.kind {
        case .progress:
            ProgressView()
                .controlSize(.small)
        case .success:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .info:
            Image(systemName: "info.circle.fill")
                .foregroundStyle(Brand.forge)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        }
    }
}

#Preview("Toast") {
    VStack {
        ToastView(
            toast: AppToast(
                title: "Everything is current",
                detail: "No pending app updates.",
                kind: .success
            ),
            onDismiss: {}
        )
        ToastView(
            toast: AppToast(
                title: "3 checks need attention",
                detail: "Open Posture to review the fixes.",
                kind: .info
            ),
            onDismiss: {}
        )
        ToastView(
            toast: AppToast(
                title: "Downloading Enterprise…",
                detail: "Verifying the signed package.",
                kind: .progress
            ),
            onDismiss: {}
        )
    }
    .padding()
    .frame(width: 420)
}
