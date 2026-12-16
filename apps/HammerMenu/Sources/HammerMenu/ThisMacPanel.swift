import AppKit
import HammerMenuCore
import SwiftUI

/// The local readiness panel. Onboarding stays narrow; the detail lives in
/// the Overview where it can be re-read after the first run.
struct ThisMacPanel: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text("This Mac")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.4)

                Spacer()

                CheckNowButton(model: model, kind: .plain, size: .small)
            }

            Card {
                VStack(alignment: .leading, spacing: 8) {
                    row("License", detail: licenseDetail, ready: isLicensed)
                    row("Reporting", detail: reportDetail, ready: model.status?.lastReport != nil)
                    row("Login item", detail: model.launchAtLogin ? "On" : "Off", ready: model.launchAtLogin)
                    row("Notifications", detail: model.notificationsEnabled ? "On" : "Off", ready: model.notificationsEnabled)
                }
            }
        }
    }

    private var isLicensed: Bool {
        if case .licensed = model.licenseState {
            return true
        }

        return false
    }

    private var licenseDetail: String {
        switch model.licenseState {
        case .licensed(let license):
            return license.organization
        case .missing:
            return "Missing"
        case .invalid:
            return "Invalid"
        case .community:
            return "Not licensed"
        }
    }

    private var reportDetail: String {
        if let last = model.status?.lastReport {
            return "Last report \(Format.timestamp(epoch: last))"
        }

        if let error = model.status?.lastReportError, !error.isEmpty {
            return error
        }

        return "No report yet"
    }

    private func row(_ title: String, detail: String, ready: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ready ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 11))
                .foregroundStyle(ready ? .green : .secondary)

            Text(title)
                .font(.system(size: 11, weight: .medium))

            Spacer()

            Text(detail)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

struct CopyValueButton: View {
    let value: String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            copied = true

            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                copied = false
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(copied ? .green : .secondary)
        }
        .buttonStyle(.plain)
        .help(copied ? "Copied" : "Copy")
    }
}
