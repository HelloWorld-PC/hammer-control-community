import HammerMenuCore
import SwiftUI

struct HealthView: View {
    @ObservedObject var model: StatusModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Back")

                Text("Health")
                    .font(.system(size: 13, weight: .semibold))

                Spacer()

                if model.doctorLoading {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 9)

            DividerLine()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    versionCard

                    if let report = model.doctorReport {
                        summary(report)
                        checks(report.checks)
                    } else if let error = model.doctorError {
                        ErrorBanner(message: error, retry: { run() })
                    } else if model.doctorLoading {
                        EmptyStateView(
                            icon: "stethoscope",
                            title: "Running diagnostics",
                            message: "Checking the engine, helper, catalog, schedule and profile."
                        )
                    } else {
                        EmptyStateView(
                            icon: "stethoscope",
                            title: "Check the installation",
                            message: "Run the engine doctor to verify the helper, catalog, schedule and prompt component."
                        )
                    }

                    HStack(spacing: 8) {
                        Button("Run diagnostics") {
                            run()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(model.doctorLoading)

                        Button("Copy diagnostics") {
                            model.copyDiagnostics()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Open logs") {
                            model.openLogs()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()
                    }
                }
                .padding(.horizontal, Layout.horizontal)
                .padding(.vertical, 14)
            }
        }
        .task {
            if model.doctorReport == nil {
                await model.runDoctor()
            }
        }
    }

    private var versionCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("App")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text("v\(Brand.version) (\(Brand.build))")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                }

                DividerLine()

                HStack {
                    Text("Engine")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text(model.engineVersion.map { "v\($0)" } ?? "not reported")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                }

                if model.engineVersionMismatch {
                    Text("The app and engine versions differ. Install the matching HammerControl.pkg.")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func summary(_ report: DoctorReport) -> some View {
        HStack(spacing: 8) {
            MetricCard(
                label: "OK",
                value: "\(report.summary.ok)",
                detail: "checks",
                tint: .green
            )
            MetricCard(
                label: "Warnings",
                value: "\(report.summary.warn)",
                detail: "checks",
                tint: report.summary.warn > 0 ? .orange : .primary
            )
            MetricCard(
                label: "Failures",
                value: "\(report.summary.fail)",
                detail: "checks",
                tint: report.summary.fail > 0 ? .red : .primary
            )
        }
    }

    private func checks(_ checks: [DoctorCheck]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionHeader(title: "Checks")

            ForEach(checks) { check in
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: icon(for: check.status))
                        .font(.system(size: 12))
                        .foregroundStyle(color(for: check.status))
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(check.name)
                            .font(.system(size: 11, weight: .medium))

                        Text(check.detail)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 0)
                }
                .padding(9)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }

    private func color(for status: String) -> Color {
        switch status {
        case "ok": return .green
        case "warn": return .orange
        default: return .red
        }
    }

    private func icon(for status: String) -> String {
        switch status {
        case "ok": return "checkmark.circle.fill"
        case "warn": return "exclamationmark.triangle.fill"
        default: return "xmark.octagon.fill"
        }
    }

    private func run() {
        Task {
            await model.runDoctor()
        }
    }
}

#Preview("Health") {
    HealthView(model: .preview(), onClose: {})
}
