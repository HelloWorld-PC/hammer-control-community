import AppKit
import HammerMenuCore
import SwiftUI

/// Local security posture with expandable checks, the settings that fix each
/// one and the full local pq-doctor report.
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

    private var pqReportURL: URL {
        Config.supportDirectory.appendingPathComponent("pq-report.json")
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

                CheckNowButton(
                    model: model,
                    kind: .plain,
                    size: .small,
                    action: { await model.checkPostureNow() }
                )
            }

            Card {
                if let posture {
                    VStack(spacing: 0) {
                        PostureRow(
                            title: "OS current",
                            severity: "High",
                            statusLabel: posture.osCurrent ? "Pass" : "Fail",
                            statusColor: posture.osCurrent ? .green : .red
                        ) {
                            Text(osDetail(posture))
                                .postureDetail()

                            if !posture.osCurrent {
                                Button("Open Software Update") {
                                    openSettings([
                                        "x-apple.systempreferences:com.apple.Software-Update-Settings.extension",
                                    ])
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        DividerLine()

                        PostureRow(
                            title: "Apps current",
                            severity: "High",
                            statusLabel: posture.appsCurrent ? "Pass" : "Fail",
                            statusColor: posture.appsCurrent ? .green : .red
                        ) {
                            Text(
                                posture.pendingApps == 0
                                    ? "No pending app updates."
                                    : "\(Format.count(posture.pendingApps, "app")) with updates available."
                            )
                            .postureDetail()

                            if !posture.appsCurrent {
                                Button("Review updates", action: onShowUpdates)
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }

                        DividerLine()

                        PostureRow(
                            title: "FileVault",
                            severity: "Critical",
                            statusLabel: posture.filevault ? "Pass" : "Fail",
                            statusColor: posture.filevault ? .green : .red
                        ) {
                            Text(
                                posture.filevault
                                    ? "FileVault is on and the startup disk is encrypted."
                                    : "FileVault is off. Turn it on to encrypt the startup disk."
                            )
                            .postureDetail()

                            if !posture.filevault {
                                Button("Open FileVault") {
                                    openSettings([
                                        "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?FileVault",
                                        "x-apple.systempreferences:com.apple.preference.security?FileVault",
                                    ])
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        DividerLine()

                        PostureRow(
                            title: "Firewall",
                            severity: "High",
                            statusLabel: posture.firewall ? "Pass" : "Fail",
                            statusColor: posture.firewall ? .green : .red
                        ) {
                            Text(
                                posture.firewall
                                    ? "The macOS firewall is on and blocking unsolicited connections."
                                    : "The macOS firewall is off. Turn it on to block unsolicited connections."
                            )
                            .postureDetail()

                            if !posture.firewall {
                                Button("Open Firewall") {
                                    openSettings([
                                        "x-apple.systempreferences:com.apple.Network-Settings.extension?Firewall",
                                        "x-apple.systempreferences:com.apple.preference.security?Firewall",
                                    ])
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        DividerLine()

                        PostureRow(
                            title: "SIP",
                            severity: "Critical",
                            statusLabel: posture.sip ? "Pass" : "Fail",
                            statusColor: posture.sip ? .green : .red
                        ) {
                            Text(
                                posture.sip
                                    ? "System Integrity Protection is on."
                                    : "SIP is off. Re-enable it from Recovery, then restart."
                            )
                            .postureDetail()

                            if !posture.sip {
                                Button("How to enable SIP") {
                                    if let url = URL(
                                        string: "https://support.apple.com/guide/security/system-integrity-protection-secb7b32a8c9/web"
                                    ) {
                                        model.open(url)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        DividerLine()

                        PostureRow(
                            title: "Post-quantum",
                            severity: "High",
                            statusLabel: pqStatusLabel,
                            statusColor: pqStatusColor
                        ) {
                            PqReportView(
                                report: model.pqReport,
                                reportURL: pqReportURL,
                                running: model.runningPqReport,
                                attesting: model.runningPqAttest,
                                onRunScan: { Task { await model.runPqReport() } },
                                onRunAttest: { Task { await model.runPqAttest() } }
                            )
                        }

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

    private var pqStatusLabel: String {
        switch model.pqReport?.readiness {
        case "ready":
            return "Pass"
        case "partial":
            return "Partial"
        case "not_ready":
            return "Fail"
        default:
            return "Unknown"
        }
    }

    private var pqStatusColor: Color {
        switch model.pqReport?.readiness {
        case "ready":
            return .green
        case "partial":
            return .orange
        case "not_ready":
            return .red
        default:
            return .secondary
        }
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

    private var lastCheckedLabel: String {
        guard let date = model.lastChecked else {
            return "Not checked yet"
        }

        return "Checked \(Format.timestamp(date))"
    }

    private func openSettings(_ candidates: [String]) {
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }
}

private struct PostureRow<Content: View>: View {
    let title: String
    let severity: String
    let statusLabel: String
    let statusColor: Color
    @ViewBuilder let content: () -> Content

    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))

                    Text(severity)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.05), in: Capsule())

                    Spacer(minLength: 4)

                    StatusPill(label: statusLabel, color: statusColor)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                content()
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 8)
    }
}

private struct PqReportView: View {
    let report: PqReport?
    let reportURL: URL
    let running: Bool
    let attesting: Bool
    let onRunScan: () -> Void
    let onRunAttest: () -> Void

    var body: some View {
        if let report {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Last scan \(Format.timestamp(epoch: report.generatedAtUnix))")
                    Spacer()
                    Text("\(report.coveragePercent ?? 0)% coverage")
                }
                .font(.system(size: 9))
                .foregroundStyle(.secondary)

                if let counts = report.counts {
                    HStack(spacing: 6) {
                        countPill("PQ", counts.pq, .green)
                        countPill("Partial", counts.partial, .orange)
                        countPill("Classical", counts.notPq, .red)
                        countPill("Info", counts.info, .secondary)
                    }
                }

                if report.findings.isEmpty {
                    Text("No findings in the latest scan.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(report.findings) { finding in
                        PqFindingView(finding: finding)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        onRunScan()
                    } label: {
                        if running {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Run scan now", systemImage: "arrow.clockwise")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(running)

                    Button {
                        onRunAttest()
                    } label: {
                        if attesting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Create attestation", systemImage: "checkmark.seal")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(attesting)

                    Button("Open report file") {
                        NSWorkspace.shared.open(reportURL)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Copy report") {
                        copyReport()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("No pq-doctor report yet.")
                    .font(.system(size: 10, weight: .medium))

                Text("Run Check now or wait for the scheduled pq-report job. The report is written to \(reportURL.lastPathComponent).")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func countPill(_ label: String, _ value: Int, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .foregroundStyle(.secondary)
            Text("\(value)")
                .fontWeight(.semibold)
                .foregroundStyle(color)
        }
        .font(.system(size: 9))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Color.primary.opacity(0.04), in: Capsule())
    }

    private func copyReport() {
        guard let text = try? String(contentsOf: reportURL, encoding: .utf8) else {
            return
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

private struct PqFindingView: View {
    let finding: PqFinding

    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    StatusPill(label: finding.statusLabel, color: statusColor)

                    Text(finding.layer ?? finding.check ?? finding.id)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                if let detail = finding.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let fix = finding.fix {
                    fixView(fix)
                }

                if let evidence = finding.evidence {
                    evidenceView(evidence)
                }

                if let connections = finding.connections, !connections.isEmpty {
                    connectionsView(connections)
                }
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
    }

    private var statusColor: Color {
        switch finding.status.lowercased() {
        case "pq":
            return .green
        case "partial":
            return .orange
        case "not_pq":
            return .red
        default:
            return .secondary
        }
    }

    @ViewBuilder
    private func fixView(_ fix: PqFix) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let summary = fix.summary, !summary.isEmpty {
                Text(summary)
                    .font(.system(size: 10))
                    .foregroundStyle(.primary.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(fix.steps ?? []) { step in
                Text(step.text)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let code = step.code, !code.isEmpty {
                    Text(code)
                        .font(.system(size: 9, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            Color.primary.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                }
            }

            if let verify = fix.verify, !verify.isEmpty {
                Text("Verify: \(verify)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Button("Copy fix") {
                copyFix(fix)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private func evidenceView(_ evidence: PqEvidence) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let endpoint = evidence.endpoint {
                Text("Endpoint: \(endpoint)")
            }
            if let version = evidence.version {
                Text("TLS \(version)")
            }
            if let keyExchange = evidence.keyExchange {
                Text("Key exchange: \(keyExchange)")
            }
            if let cert = evidence.cert {
                if let subject = cert.subject {
                    Text("Certificate: \(subject)")
                }
                if let issuer = cert.issuer {
                    Text("Issuer: \(issuer)")
                }
                if let algorithm = cert.keyAlgorithm {
                    Text("Key: \(algorithm)\(cert.keySize.map { " \($0)" } ?? "")")
                }
                if let expires = cert.notAfterUnix {
                    Text("Expires: \(Format.timestamp(epoch: expires))")
                }
            }
        }
        .font(.system(size: 9))
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func connectionsView(_ connections: [PqConnection]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Connections")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)

            ForEach(connections.prefix(6)) { connection in
                HStack(spacing: 5) {
                    Text(connection.serverName ?? connection.server ?? connection.client ?? "connection")
                        .lineLimit(1)
                    Spacer()
                    Text(connection.status ?? "unknown")
                        .foregroundStyle(connection.status == "pq" ? .green : .secondary)
                }
                .font(.system(size: 9, design: .monospaced))
            }
        }
    }

    private func copyFix(_ fix: PqFix) {
        var parts: [String] = []

        if let summary = fix.summary, !summary.isEmpty {
            parts.append(summary)
        }

        for step in fix.steps ?? [] {
            var text = step.text
            if let code = step.code, !code.isEmpty {
                text += "\n\(code)"
            }
            parts.append(text)
        }

        if let verify = fix.verify, !verify.isEmpty {
            parts.append("Verify: \(verify)")
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(parts.joined(separator: "\n\n"), forType: .string)
    }
}

private extension View {
    func postureDetail() -> some View {
        self
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview("Posture") {
    PosturePanel(model: .preview(), onShowUpdates: {})
        .padding()
        .frame(width: 460)
}
