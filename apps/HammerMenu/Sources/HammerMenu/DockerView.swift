import AppKit
import HammerMenuCore
import SwiftUI

struct DockerView: View {
    @ObservedObject var model: StatusModel
    let onBack: () -> Void

    @StateObject private var docker = DockerModel()
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                    backButton
                    header

                    if docker.loading {
                        loadingCard
                    } else if docker.cleaning {
                        cleaningCard
                    } else if let result = docker.result {
                        successCard(result)
                    } else if let scan = docker.scan {
                        if !scan.available {
                            unavailableCard(scan.error)
                        } else if scan.resources.isEmpty {
                            emptyCard(
                                "Docker is clean",
                                "No images, containers, volumes or build cache were found."
                            )
                        } else {
                            summaryCard(scan)
                            sections(scan)
                        }
                    } else {
                        loadingCard
                    }
                }
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Layout.horizontal)
                .padding(.vertical, 12)
            }

            if showsBar {
                selectionBar
            }
        }
        .onAppear {
            if docker.scan == nil, !docker.loading {
                docker.refresh()
            }
        }
        .confirmationDialog(
            "Remove the selected Docker resources?",
            isPresented: $confirm,
            titleVisibility: .visible
        ) {
            Button("Remove \(Format.bytes(docker.selectedBytes))", role: .destructive) {
                docker.clean { result in
                    model.showToast(
                        title: "Removed \(Format.count(result.removedCount, "Docker resource"))",
                        detail: result.failedCount > 0
                            ? "\(result.failedCount) could not be removed. They may still be in use."
                            : "\(Format.bytes(result.removedBytes)) reclaimed.",
                        kind: result.removedCount > 0 ? .success : .error
                    )
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Images and containers can be pulled or recreated. Volumes may contain data and cannot be recovered."
            )
        }
    }

    private var backButton: some View {
        Button(action: onBack) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .bold))

                Text("Choose what to clean")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(Brand.forge)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("Docker")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))

                Text("Deep dive")
                    .font(.system(size: 8, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.4)
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.blue.opacity(0.12), in: Capsule())
            }

            Text("Images, containers, volumes and build cache, with what each one costs.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func summaryCard(_ scan: DockerScan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Format.bytes(scan.bytes))
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Brand.forge)

            Text("across \(Format.count(scan.resources.count, "Docker resource"))")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                ForEach(DockerResourceKind.allCases, id: \.self) { kind in
                    let count = scan.resources(for: kind).count

                    if count > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: kind.systemImage)
                                .font(.system(size: 9))

                            Text("\(count) \(kind.title.lowercased())")
                                .font(.system(size: 9))
                        }
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private func sections(_ scan: DockerScan) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(DockerResourceKind.allCases, id: \.self) { kind in
                let resources = scan.resources(for: kind)

                if !resources.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(kind.title.uppercased())
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(.tertiary)

                            Spacer()

                            Text(Format.count(resources.count, "item"))
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 2)

                        VStack(spacing: 0) {
                            ForEach(resources) { resource in
                                resourceRow(resource)
                            }
                        }
                        .background(cardBackground)
                    }
                }
            }

            Text("Volumes are not selected by default. They may contain data.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }

    private func resourceRow(_ resource: DockerResource) -> some View {
        let isSelected = docker.selected.contains(resource.id)
        let disabled = resource.isRunning

        return HStack(spacing: 10) {
            Button {
                docker.toggle(resource)
            } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(
                        disabled
                            ? Color.secondary.opacity(0.25)
                            : (isSelected ? Brand.forge : Color.secondary.opacity(0.5))
                    )
            }
            .buttonStyle(.plain)
            .disabled(disabled)
            .accessibilityLabel(
                disabled
                    ? "\(resource.title) is running and cannot be selected"
                    : (isSelected ? "Deselect \(resource.title)" : "Select \(resource.title)")
            )

            Image(systemName: resource.kind.systemImage)
                .font(.system(size: 12))
                .foregroundStyle(color(for: resource.kind))
                .frame(width: 28, height: 28)
                .background(
                    color(for: resource.kind).opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(resource.title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(resource.subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            if resource.isRunning {
                Text("Running")
                    .font(.system(size: 8, weight: .semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(.green)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.green.opacity(0.12), in: Capsule())
            }

            Text(resource.bytes > 0 ? Format.bytes(resource.bytes) : "Size unavailable")
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.4)
        }
    }

    private func unavailableCard(_ message: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Docker is not running")
                .font(.system(size: 14, weight: .semibold))

            Text(
                message?.isEmpty == false
                    ? message!
                    : "Start Docker Desktop to see images, containers and volumes."
            )
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    NSWorkspace.shared.open(
                        URL(fileURLWithPath: "/Applications/Docker.app")
                    )
                } label: {
                    Label("Open Docker Desktop", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(UtilitySecondaryButtonStyle())

                Button {
                    docker.refresh()
                } label: {
                    Label("Try again", systemImage: "arrow.clockwise")
                }
                .buttonStyle(UtilitySecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private func emptyCard(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))

            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Button {
                docker.refresh()
            } label: {
                Label("Scan again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(UtilitySecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private var loadingCard: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)

            Text("Reading Docker images, containers and volumes…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private var cleaningCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)

                Text("Removing Docker resources…")
                    .font(.system(size: 12, weight: .medium))

                Spacer()

                Text("\(Int(docker.progress * 100))%")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Brand.forge)
            }

            ProgressView(value: docker.progress)
                .tint(Brand.forge)
        }
        .padding(14)
        .background(cardBackground)
    }

    private func successCard(_ result: CleanupResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.green)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Removed \(Format.count(result.removedCount, "Docker resource"))")
                        .font(.system(size: 15, weight: .semibold))

                    Text(
                        result.failedCount > 0
                            ? "\(result.failedCount) could not be removed. They may still be in use."
                            : "\(Format.bytes(result.removedBytes)) reclaimed."
                    )
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }
            }

            Button {
                docker.refresh()
            } label: {
                Label("Scan again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(UtilitySecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private var showsBar: Bool {
        docker.scan?.available == true
            && docker.scan?.resources.isEmpty == false
            && docker.result == nil
            && !docker.cleaning
            && !docker.loading
    }

    private var selectionBar: some View {
        VStack(spacing: 0) {
            DividerLine()

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Format.count(docker.selectedResources.count, "resource")) selected")
                        .font(.system(size: 11, weight: .medium))

                    Text(Format.bytes(docker.selectedBytes))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer()

                Button {
                    confirm = true
                } label: {
                    Label("Remove selected", systemImage: "trash")
                }
                .buttonStyle(UtilityPrimaryButtonStyle(compact: true))
                .disabled(docker.selectedResources.isEmpty || docker.cleaning)
                .frame(width: 190)
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 10)
        }
        .background(.bar)
    }

    private func color(for kind: DockerResourceKind) -> Color {
        switch kind {
        case .image:
            return .blue
        case .container:
            return .purple
        case .volume:
            return .orange
        case .buildCache:
            return .brown
        }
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

@MainActor
final class DockerModel: ObservableObject {
    @Published private(set) var scan: DockerScan?
    @Published private(set) var loading = false
    @Published private(set) var cleaning = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var result: CleanupResult?
    @Published var selected: Set<String> = []

    private let scanner = DockerScanner()
    private var scanTask: Task<Void, Never>?
    private var cleanTask: Task<Void, Never>?

    var selectedResources: [DockerResource] {
        scan?.resources.filter { selected.contains($0.id) } ?? []
    }

    var selectedBytes: Int64 {
        selectedResources.reduce(0) { $0 + $1.bytes }
    }

    func refresh() {
        scanTask?.cancel()
        loading = true
        cleaning = false
        result = nil
        progress = 0
        let scanner = self.scanner

        scanTask = Task { [weak self] in
            let scan = await Task.detached(priority: .userInitiated) {
                scanner.scan()
            }.value

            guard !Task.isCancelled, let self else {
                return
            }

            self.scan = scan
            self.selected = Set(
                scan.resources
                    .filter { !$0.isRunning && $0.kind != .volume }
                    .map(\.id)
            )
            self.loading = false
        }
    }

    func toggle(_ resource: DockerResource) {
        guard !resource.isRunning else {
            return
        }

        if selected.contains(resource.id) {
            selected.remove(resource.id)
        } else {
            selected.insert(resource.id)
        }
    }

    func clean(onFinish: @escaping (CleanupResult) -> Void) {
        let resources = selectedResources

        guard !resources.isEmpty, !cleaning else {
            return
        }

        cleanTask?.cancel()
        cleaning = true
        progress = 0
        result = nil
        let scanner = self.scanner
        let progressHandler: @Sendable (Double) -> Void = { [weak self] value in
            Task { @MainActor in
                self?.progress = value
            }
        }

        cleanTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                scanner.clean(resources, progress: progressHandler)
            }.value

            guard let self else {
                return
            }

            self.cleaning = false
            self.progress = 1
            self.result = result
            self.scan = nil
            self.selected = []
            onFinish(result)
        }
    }
}
