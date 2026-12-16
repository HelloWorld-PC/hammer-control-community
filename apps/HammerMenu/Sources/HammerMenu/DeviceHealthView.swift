import AppKit
import HammerMenuCore
import SwiftUI

struct DeviceHealthView: View {
    @ObservedObject var model: StatusModel
    let onBack: () -> Void

    @StateObject private var health = DeviceHealthModel()

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            backButton
            header

            if let report = health.report {
                HStack(alignment: .top, spacing: 12) {
                    if let battery = report.battery {
                        batteryCard(battery)
                    }

                    if let storage = report.storage {
                        storageCard(storage)
                    }
                }

                summaryCard(report)
            } else if health.loading {
                loadingCard
            } else {
                emptyCard
            }
        }
        .onAppear {
            if health.report == nil, !health.loading {
                health.refresh()
            }
        }
    }

    private var backButton: some View {
        Button(action: onBack) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .bold))

                Text("Utilities")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(Brand.forge)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Device health")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))

                    Text("Battery and storage")
                        .font(.system(size: 8, weight: .semibold))
                        .textCase(.uppercase)
                        .tracking(0.4)
                        .foregroundStyle(.green)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.12), in: Capsule())
                }

                Text("Battery condition, cycle count, storage use and SMART status at a glance.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button {
                health.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Read again")
            .disabled(health.loading)
        }
    }

    private func batteryCard(_ battery: BatteryHealth) -> some View {
        let tone = batteryTone(battery)

        return healthCard(tone: tone) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "battery.75")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tone)

                    Text("Battery")
                        .font(.system(size: 11, weight: .semibold))

                    Spacer()

                    badge(battery.condition, tone: tone)
                }

                HStack(spacing: 12) {
                    HealthRing(
                        value: Double(battery.maxCapacityPercent ?? 0) / 100,
                        colors: ringColors(tone),
                        icon: "bolt.fill",
                        label: "health"
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        if let percent = battery.maxCapacityPercent {
                            stat("Maximum capacity", "\(percent)%")
                        }

                        if let cycles = battery.cycleCount {
                            stat("Cycle count", String(cycles))
                        }

                        if let temperature = temperature(battery.temperatureCelsius) {
                            stat("Temperature", temperature)
                        }

                        stat(
                            "Power",
                            battery.isCharging
                                ? "Charging"
                                : (battery.isPluggedIn ? "Plugged in" : "On battery")
                        )
                    }
                }
            }
        }
    }

    private func storageCard(_ storage: StorageHealth) -> some View {
        let tone = smartTone(storage.smartStatus)

        return healthCard(tone: tone) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tone)

                    Text("Storage")
                        .font(.system(size: 11, weight: .semibold))

                    Spacer()

                    badge(storage.smartStatus ?? "Unknown", tone: tone)
                }

                HStack(spacing: 12) {
                    HealthRing(
                        value: Double(storage.usedPercent) / 100,
                        colors: [Brand.forge, Brand.forgeDeep],
                        icon: "internaldrive.fill",
                        label: "used"
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        stat("Used", Format.bytes(storage.usedBytes))
                        stat("Free", Format.bytes(storage.freeBytes))
                        stat("Total", Format.bytes(storage.totalBytes))
                    }
                }

                if let media = storage.mediaName {
                    Text(media)
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }

    private func summaryCard(_ report: DeviceHealthReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Brand.forge)

                Text("Health report")
                    .font(.system(size: 12, weight: .semibold))

                Spacer()

                Text(Format.timestamp(report.collectedAt))
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }

            Text("Copy a plain-text summary for a support ticket or an inventory record.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(report.summary, forType: .string)
                model.showToast(
                    title: "Report copied",
                    detail: "Battery and storage details are on the clipboard.",
                    kind: .success
                )
            } label: {
                Label("Copy report", systemImage: "doc.on.doc")
            }
            .buttonStyle(UtilityPrimaryButtonStyle())
        }
        .padding(14)
        .background(cardBackground)
    }

    private var loadingCard: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)

            Text("Reading battery and storage…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Health is not available")
                .font(.system(size: 14, weight: .semibold))

            Text("This Mac did not report a battery or a readable startup disk.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Button {
                health.refresh()
            } label: {
                Label("Read again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(UtilitySecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private func healthCard<Content: View>(
        tone: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tone.opacity(0.13), Color.primary.opacity(0.04)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(tone.opacity(0.18), lineWidth: 0.8)
            )
    }

    private func stat(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)

            Spacer(minLength: 4)

            Text(value)
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    private func badge(_ text: String, tone: Color) -> some View {
        Text(text)
            .font(.system(size: 8, weight: .semibold))
            .textCase(.uppercase)
            .tracking(0.3)
            .foregroundStyle(tone)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tone.opacity(0.12), in: Capsule())
    }

    private func batteryTone(_ battery: BatteryHealth) -> Color {
        guard let percent = battery.maxCapacityPercent else {
            return .gray
        }

        if battery.condition != "Normal" || percent < 60 {
            return .red
        }

        if percent < 80 {
            return .orange
        }

        return .green
    }

    private func smartTone(_ status: String?) -> Color {
        switch status?.lowercased() {
        case "verified":
            return .green
        case "not supported", "unknown", nil:
            return .orange
        default:
            return .red
        }
    }

    private func ringColors(_ tone: Color) -> [Color] {
        [tone.opacity(0.65), tone]
    }

    private func temperature(_ value: Double?) -> String? {
        guard let value else {
            return nil
        }

        return String(format: "%.1f °C", value)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.primary.opacity(0.04))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8)
            )
    }
}

private struct HealthRing: View {
    let value: Double
    let colors: [Color]
    let icon: String
    let label: String

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: 9)

            Circle()
                .trim(from: 0, to: max(0.02, min(1, value)))
                .stroke(
                    AngularGradient(
                        colors: colors + [colors.first ?? .accentColor],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 9, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.7), value: value)

            VStack(spacing: 1) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(colors.last ?? .accentColor)

                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()

                Text(label)
                    .font(.system(size: 7, weight: .medium))
                    .textCase(.uppercase)
                    .tracking(0.4)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 96, height: 96)
    }
}

@MainActor
final class DeviceHealthModel: ObservableObject {
    @Published private(set) var report: DeviceHealthReport?
    @Published private(set) var loading = false

    private let reader = DeviceHealthReader()
    private var task: Task<Void, Never>?

    func refresh() {
        guard !loading else {
            return
        }

        loading = true
        let reader = self.reader

        task = Task { [weak self] in
            let report = await Task.detached(priority: .userInitiated) {
                reader.read()
            }.value

            guard let self else {
                return
            }

            self.report = report
            self.loading = false
        }
    }
}
