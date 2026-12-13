#if ENTERPRISE
import HammerMenuCore
import SwiftUI

/// First-run Enterprise screen. It confirms what the administrator already
/// configured instead of asking the user to configure it again.
struct EnterpriseOnboardingView: View {
    @ObservedObject var model: StatusModel
    let onComplete: () -> Void
    let onOpenSettings: () -> Void
    @State private var code = ""

    var body: some View {
        ZStack {
            PanelBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header

                    HStack(alignment: .top, spacing: 28) {
                        welcome
                        readiness
                    }

                    footer
                }
                .frame(maxWidth: 900)
                .padding(40)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            BrandMark(size: 46)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(Brand.displayName)
                        .font(.system(size: 24, weight: .semibold))

                    EditionPill(edition: .enterprise)
                }

                Text("Fleet patching, exposure and signed evidence")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Welcome to Enterprise")
                .font(.system(size: 18, weight: .semibold))

            Text("This Mac is managed by your organization. The license, control plane and updates are configured by your administrator.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let enrollment = model.enrollment {
                Label(
                    "\(enrollment.organization.name) · \(enrollment.environment.name)",
                    systemImage: "checkmark.circle.fill"
                )
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.green)
            } else if isLicensed {
                Label("Configured by your administrator", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Brand.forge)
            } else {
                connectCard
            }

            licenseCard

            Text("Updates are managed by your administrator. This app does not check the public update feed.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connect this Mac")
                .font(.system(size: 13, weight: .semibold))

            Text("Open Hammer Control, go to Connect a Mac, generate a code, and paste it here.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("Codes expire after 60 seconds. Generate a new one if it expires.")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                TextField("enr_...", text: $code)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))

                Button {
                    Task {
                        await model.claimEnrollment(code: code)
                    }
                } label: {
                    if model.enrolling {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Connect")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Brand.forge)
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
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 11))
    }

    @ViewBuilder
    private var licenseCard: some View {        if case .licensed(let license) = model.licenseState {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(Brand.forge)

                    Text("Licensed")
                        .font(.system(size: 11, weight: .semibold))

                    Spacer()

                    Text(license.plan.capitalized)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Text(license.organization)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)

                Text("Expires \(license.expiresAt)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 11))
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .stroke(Brand.forge.opacity(0.2), lineWidth: 0.5)
            )
        } else if case .invalid(let reason) = model.licenseState {
            Label("License invalid: \(reason)", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Label("License required. Ask your administrator.", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
        }
    }

    private var readiness: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("This Mac")
                .font(.system(size: 14, weight: .semibold))

            readinessRow(
                "License",
                detail: licenseDetail,
                ready: isLicensed
            )
            readinessRow(
                "Engine",
                detail: engineDetail,
                ready: model.engineAvailable
            )
            readinessRow(
                "Control plane",
                detail: reportDetail,
                ready: model.status?.lastReport != nil
            )
            readinessRow(
                "Login item",
                detail: model.launchAtLogin ? "On" : "Off",
                ready: model.launchAtLogin
            )
            readinessRow(
                "Notifications",
                detail: model.notificationsEnabled ? "On" : "Off",
                ready: model.notificationsEnabled
            )
            readinessRow(
                "Catalog",
                detail: catalogDetail,
                ready: model.status?.catalog != nil
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    private var engineDetail: String {
        guard model.engineAvailable else {
            return "Not found"
        }

        return model.engineVersion.map { "v\($0)" } ?? "Found"
    }

    private var reportDetail: String {
        if let last = model.status?.lastReport {
            return "Last report \(Format.relative(last))"
        }

        if let error = model.status?.lastReportError, !error.isEmpty {
            return error
        }

        return "No report yet"
    }

    private var catalogDetail: String {
        guard let catalog = model.status?.catalog else {
            return "Not loaded"
        }

        return String(catalog.digest.prefix(12)) + "…"
    }

    private func readinessRow(_ title: String, detail: String, ready: Bool) -> some View {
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
        .padding(.vertical, 3)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                onComplete()
            } label: {
                Text("Start using Hammer Control")
                    .frame(minWidth: 170)
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.forge)
            .disabled(model.enrollment == nil && !isLicensed)

            Button("Open dashboard") {
                model.openHammerControl()
            }
            .buttonStyle(.bordered)

            Button("Settings") {
                onOpenSettings()
            }
            .buttonStyle(.bordered)

            Button("Support") {
                model.open(Brand.support)
            }
            .buttonStyle(.bordered)

            Spacer()

            Text("Run this check again from the sidebar.")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
        }
    }
}
#endif
