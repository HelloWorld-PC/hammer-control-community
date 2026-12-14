import AppKit
import HammerMenuCore
import SwiftUI

/// The connection and identity of this Mac, after onboarding.
struct ProfileView: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                header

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

                Text("Connection, identity and keys for this Mac")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                Task { await model.refreshNow() }
            } label: {
                Label("Check now", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(model.loading)
        }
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
            row("Report interval", "\(enrollment.reportIntervalHours) hours")
            row("Enrolled", enrollment.enrolledAt)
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
                row("Catalog loaded", Format.relative(catalog.loadedAt))
            }

            row("Enrollment token", "Stored in enrollment.json, mode 0600")
        }
    }

    private func licenseOnly(_ license: EnterpriseLicense) -> some View {
        section("Organization") {
            row("Organization", license.organization)
            row("Plan", license.plan.capitalized)
            row("Expires", license.expiresAt)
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
                row("Issued", license.issuedAt)
                row("Expires", license.expiresAt)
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
