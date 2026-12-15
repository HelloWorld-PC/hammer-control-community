import AppKit
import HammerMenuCore
import SwiftUI

/// Local security posture with the settings and views that fix each check.
struct PosturePanel: View {
    @ObservedObject var model: StatusModel
    let onShowUpdates: () -> Void

    private var posture: PostureStatus? {
        model.status?.posture
    }

    private var compliant: Bool {
        guard let posture else { return false }
        return posture.osCurrent
            && posture.appsCurrent
            && posture.filevault
            && posture.firewall
            && posture.sip
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text("Posture")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.4)

                Spacer()

                if posture != nil {
                    StatusPill(
                        label: compliant ? "Compliant" : "Needs attention",
                        color: compliant ? .green : .red
                    )
                }

                Button {
                    Task { await model.checkPostureNow() }
                } label: {
                    if model.checkingPosture {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Check now", systemImage: "arrow.clockwise")
                            .font(.system(size: 10, weight: .medium))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Brand.forge)
                .disabled(model.checkingPosture || model.loading)
            }

            Card {
                if let posture {
                    VStack(spacing: 0) {
                        osRow(posture)
                        DividerLine()
                        appsRow(posture)
                        DividerLine()
                        fileVaultRow(posture)
                        DividerLine()
                        firewallRow(posture)
                        DividerLine()
                        sipRow(posture)

                        DividerLine()

                        HStack(spacing: 6) {
                            Image(systemName: "lock.shield")
                                .font(.system(size: 9))
                            Text("pq-doctor runs hourly in the background.")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(lastCheckedLabel)
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.top, 8)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No posture data yet")
                            .font(.system(size: 11, weight: .medium))
                        Text("Run Check now to read FileVault, firewall, SIP, macOS updates and pending apps from this Mac.")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func osRow(_ posture: PostureStatus) -> some View {
        row(
            title: "OS current",
            severity: "High",
            passed: posture.osCurrent,
            detail: osDetail(posture),
            actionTitle: posture.osCurrent ? nil : "Open Software Update",
            action: posture.osCurrent ? nil : {
                openSettings([
                    "x-apple.systempreferences:com.apple.Software-Update-Settings.extension",
                ])
            }
        )
    }

    private func osDetail(_ posture: PostureStatus) -> String {
        if posture.osCurrent {
            return "\(posture.osInstalled) is current."
        }

        if let update = posture.osUpdate {
            return "\(update) is available. This Mac runs \(posture.osInstalled)."
        }

        return "This Mac is not on the current macOS version."
    }

    private func appsRow(_ posture: PostureStatus) -> some View {
        row(
            title: "Apps current",
            severity: "High",
            passed: posture.appsCurrent,
            detail: posture.pendingApps == 0
                ? "No pending app updates."
                : "\(Format.count(posture.pendingApps, "app")) with updates available.",
            actionTitle: posture.appsCurrent ? nil : "Review updates",
            action: posture.appsCurrent ? nil : onShowUpdates
        )
    }

    private func fileVaultRow(_ posture: PostureStatus) -> some View {
        row(
            title: "FileVault",
            severity: "Critical",
            passed: posture.filevault,
            detail: posture.filevault
                ? "FileVault is on and the startup disk is encrypted."
                : "FileVault is off. Turn it on to encrypt the startup disk.",
            actionTitle: posture.filevault ? nil : "Open FileVault",
            action: posture.filevault ? nil : {
                openSettings([
                    "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?FileVault",
                    "x-apple.systempreferences:com.apple.preference.security?FileVault",
                ])
            }
        )
    }

    private func firewallRow(_ posture: PostureStatus) -> some View {
        row(
            title: "Firewall",
            severity: "High",
            passed: posture.firewall,
            detail: posture.firewall
                ? "The macOS firewall is on and blocking unsolicited connections."
                : "The macOS firewall is off. Turn it on to block unsolicited connections.",
            actionTitle: posture.firewall ? nil : "Open Firewall",
            action: posture.firewall ? nil : {
                openSettings([
                    "x-apple.systempreferences:com.apple.Network-Settings.extension?Firewall",
                    "x-apple.systempreferences:com.apple.preference.security?Firewall",
                ])
            }
        )
    }

    private func sipRow(_ posture: PostureStatus) -> some View {
        row(
            title: "SIP",
            severity: "Critical",
            passed: posture.sip,
            detail: posture.sip
                ? "System Integrity Protection is on."
                : "SIP is off. Re-enable it from Recovery, then restart.",
            actionTitle: posture.sip ? nil : "How to enable SIP",
            action: posture.sip ? nil : {
                if let url = URL(
                    string: "https://support.apple.com/guide/security/system-integrity-protection-secb7b32a8c9/web"
                ) {
                    model.open(url)
                }
            }
        )
    }

    private func row(
        title: String,
        severity: String,
        passed: Bool,
        detail: String,
        actionTitle: String?,
        action: (() -> Void)?
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: passed ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(passed ? .green : .red)

                Text(title)
                    .font(.system(size: 12, weight: .medium))

                Text(severity)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Color.primary.opacity(0.05), in: Capsule())

                Spacer()

                StatusPill(label: passed ? "Pass" : "Fail", color: passed ? .green : .red)
            }

            Text(detail)
                .font(.system(size: 10))
                .foregroundStyle(passed ? Color.secondary : Color.primary.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 18)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .padding(.leading, 18)
            }
        }
        .padding(.vertical, 7)
    }

    private var lastCheckedLabel: String {
        guard let date = model.lastChecked else {
            return "Not checked yet"
        }

        return "Checked \(Format.relative(Int(date.timeIntervalSince1970)))"
    }

    private func openSettings(_ candidates: [String]) {
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }
}

#Preview("Posture") {
    PosturePanel(model: .preview(), onShowUpdates: {})
        .padding()
        .frame(width: 420)
}
