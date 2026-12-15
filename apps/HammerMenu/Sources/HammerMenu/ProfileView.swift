import AppKit
import HammerMenuCore
import SwiftUI

/// The connection and identity of this Mac, after onboarding.
struct ProfileView: View {
    @ObservedObject var model: StatusModel
    @State private var code = ""
    @State private var showReconnect = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                header
                workspace
                connection

                if let enrollment = model.enrollment {
                    organization(enrollment)
                    environment(enrollment)
                    catalog(enrollment)
                } else if case .licensed(let license) = model.licenseState {
                    licenseOnly(license)
                } else {
                    EmptyStateView(
                        icon: "person.crop.circle.badge.questionmark",
                        title: "Not connected",
                        message: "Connect this Mac to an organization to see its profile."
                    )
                }

                device
                license
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack(spacing: 12) {
            BrandMark(size: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text("Profile")
                    .font(.system(size: 20, weight: .semibold))

                Text("Workspace, license and this Mac")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            CheckNowButton(model: model, kind: .bordered, size: .small)
        }
    }

    private var connection: some View {
        section("Connection") {
            HStack(spacing: 8) {
                Circle()
                    .fill(connected ? Color.green : Color.orange)
                    .frame(width: 6, height: 6)

                Text(connected ? "Connected" : "Needs attention")
                    .font(.system(size: 11, weight: .medium))

                Spacer()

                if let last = model.status?.lastReport {
                    Text("Last report \(Format.timestamp(epoch: last))")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }

            if let error = model.status?.lastReportError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !connected || showReconnect {
                Text("Paste a one-time code from Settings, Add a MacBook. The code expires in 60 seconds.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    TextField("enr_...", text: $code)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))

                    Button {
                        Task {
                            await model.claimEnrollment(code: code)

                            if model.enrollmentError == nil {
                                code = ""
                                showReconnect = false
                            }
                        }
                    } label: {
                        if model.enrolling {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("Connect")
                        }
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                    .controlSize(.small)
                    .disabled(
                        model.enrolling ||
                            code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }

                if let error = model.enrollmentError {
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Button("Reconnect with a new code") {
                    showReconnect = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Brand.forge)
            }
        }
    }

    private var connected: Bool {
        guard model.enrollment != nil else {
            return false
        }

        guard let error = model.status?.lastReportError, !error.isEmpty else {
            return true
        }

        return !isAuthError(error)
    }

    private func isAuthError(_ message: String) -> Bool {
        let lower = message.lowercased()

        return lower.contains("401")
            || lower.contains("unauthorized")
            || lower.contains("invalid bearer token")
    }

    private var workspace: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: licenseIcon)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(licenseTint)
                        .frame(width: 34, height: 34)
                        .background(
                            licenseTint.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(licenseTitle)
                            .font(.system(size: 14, weight: .semibold))

                        Text(workspaceSubtitle)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    if case .licensed(let license) = model.licenseState {
                        StatusPill(label: license.plan.capitalized, color: .secondary)
                    }
                }

                DividerLine()

                HStack(alignment: .top, spacing: 18) {
                    workspaceFact("Organization", organizationName)
                    workspaceFact("Environment", environmentName)
                    workspaceFact("Expires", expiryLabel)
                }

                if case .licensed = model.licenseState {
                    Text("Managed by your administrator. Policy, updates and evidence come from the control plane.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func workspaceFact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.tertiary)
                .textCase(.uppercase)
                .tracking(0.3)

            Text(value)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var licenseTitle: String {
        switch model.licenseState {
        case .licensed:
            return "Licensed"
        case .missing:
            return "License required"
        case .invalid:
            return "License invalid"
        case .community:
            return "Community edition"
        }
    }

    private var licenseIcon: String {
        switch model.licenseState {
        case .licensed:
            return "checkmark.seal.fill"
        case .missing, .invalid:
            return "exclamationmark.triangle.fill"
        case .community:
            return "person.crop.circle"
        }
    }

    private var licenseTint: Color {
        switch model.licenseState {
        case .licensed:
            return .green
        case .missing:
            return .orange
        case .invalid:
            return .red
        case .community:
            return .secondary
        }
    }

    private var workspaceSubtitle: String {
        switch model.licenseState {
        case .licensed:
            return "This Mac is managed by your organization."
        case .missing:
            return "Ask your administrator for a license or managed profile."
        case .invalid(let reason):
            return "The license could not be verified: \(reason)"
        case .community:
            return "Local updates only. Connect an organization to report to a control plane."
        }
    }

    private var organizationName: String {
        if let enrollment = model.enrollment {
            return enrollment.organization.name
        }

        if case .licensed(let license) = model.licenseState {
            return license.organization
        }

        return "Not connected"
    }

    private var environmentName: String {
        model.enrollment?.environment.name ?? "Managed profile"
    }

    private var expiryLabel: String {
        if case .licensed(let license) = model.licenseState {
            return Format.timestamp(iso: license.expiresAt)
        }

        return "Not recorded"
    }

    private func organization(_ enrollment: Enrollment) -> some View {
        section("Organization and user") {
            row("Organization", enrollment.organization.name)
            row("Organization ID", enrollment.organization.publicId, copy: true)

            if let user = enrollment.user {
                row("Enrolled by", user.name)
                row("User ID", user.publicId, copy: true)
            } else {
                row("Enrolled by", "Not recorded on this Mac")
            }

            row("Mac user", NSUserName())
        }
    }

    private func environment(_ enrollment: Enrollment) -> some View {
        section("Environment") {
            row("Name", enrollment.environment.name)
            row("Environment ID", enrollment.environment.publicId, copy: true)
            row("Kind", enrollment.environment.kind.capitalized)
            row("Control plane", enrollment.controlPlaneURL, copy: true)
            row("Dashboard", enrollment.dashboardURL, copy: true)
            row("Report interval", "Every \(enrollment.reportIntervalMinutes ?? 5) minutes")
            row(
                "PQ report interval",
                "Every \(enrollment.pqReportIntervalMinutes ?? 60) minutes"
            )
            row("Check interval", "Every \(enrollment.checkIntervalHours) hours")
            row("Enrolled", Format.timestamp(iso: enrollment.enrolledAt))
        }
    }

    private func catalog(_ enrollment: Enrollment) -> some View {
        section("Catalog trust") {
            if let url = enrollment.catalogURL {
                row("Catalog URL", url, copy: true)
            }

            if let key = enrollment.catalogPQPublicKey, !key.isEmpty {
                DisclosureGroup("ML-DSA-65 catalog key") {
                    HStack(alignment: .top, spacing: 6) {
                        Text(key)
                            .font(.system(size: 9, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)

                        CopyValueButton(value: key)
                    }
                    .padding(.top, 6)
                }
                .font(.system(size: 11, weight: .medium))
            }

            if let catalog = model.status?.catalog {
                row("Catalog digest", catalog.digest, copy: true)
                row("Catalog loaded", Format.timestamp(epoch: catalog.loadedAt))
            }

            row("Enrollment token", "Stored in enrollment.json, mode 0600")
        }
    }

    private func licenseOnly(_ license: EnterpriseLicense) -> some View {
        section("Organization") {
            row("Organization", license.organization)
            row("Plan", license.plan.capitalized)
            row("Expires", Format.timestamp(iso: license.expiresAt))
            Text("This Mac was configured by a managed profile. Organization IDs appear after a self-serve enrollment.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var device: some View {
        section("This Mac") {
            row("Hostname", Host.current().localizedName ?? ProcessInfo.processInfo.hostName)
            row("Mac user", NSUserName())
            row("macOS", ProcessInfo.processInfo.operatingSystemVersionString)
            row("App", "v\(Brand.version) (\(Brand.build))")
            row("Engine", model.engineVersion.map { "v\($0)" } ?? "Not found")
            row("Engine path", Config.patchEngineBinary, copy: true)
        }
    }

    private var license: some View {
        section("License") {
            switch model.licenseState {
            case .licensed(let license):
                row("Plan", license.plan.capitalized)
                row("Organization", license.organization)
                row("Issued", Format.timestamp(iso: license.issuedAt))
                row("Expires", Format.timestamp(iso: license.expiresAt))
                row("Features", license.features.joined(separator: ", "))
            case .missing:
                row("Status", "Missing")
            case .invalid(let reason):
                row("Status", "Invalid: \(reason)")
            case .community:
                row("Status", "Not licensed")
            }
        }
    }

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionHeader(title: title)
            Card { content() }
        }
    }

    private func row(_ label: String, _ value: String, copy: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 130, alignment: .leading)

            if copy {
                HStack(alignment: .top, spacing: 6) {
                    Text(value)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    CopyValueButton(value: value)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(value)
                    .font(.system(size: 11))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
