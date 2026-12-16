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

                            if !scan.resources.isEmpty {
                                sections(scan)
                            }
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

            Text("Images, containers, volumes and build cache, grouped by project.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func summaryCard(_ scan: DockerScan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Format.bytes(scan.bytes))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Brand.forge)

                    Text("across \(Format.count(scan.projects.count, "project")) and \(Format.count(scan.resources.count, "resource"))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Button {
                    docker.toggleAll()
                } label: {
                    Text(docker.allSelectableSelected ? "Clear selection" : "Select all")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Brand.forge)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(docker.selectableResources.isEmpty)
            }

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
        VStack(alignment: .leading, spacing: 16) {
            ForEach(scan.projects) { project in
                let expanded = !docker.collapsed.contains(project.id)

                VStack(alignment: .leading, spacing: 6) {
                    projectHeader(project, expanded: expanded)

                    if expanded {
                        VStack(spacing: 0) {
                            ForEach(project.resources) { resource in
                                resourceRow(resource)
                            }
                        }
                        .background(cardBackground)
                    }
                }
            }

            Text("Volumes and build cache are not selected by default. Volumes may contain data.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }

    private func projectHeader(_ project: DockerProject, expanded: Bool) -> some View {
        HStack(spacing: 6) {
            Button {
                docker.toggleExpanded(project)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))

                    Image(
                        systemName: project.containsOnlyBuildCache
                            ? "hammer"
                            : (project.containsOnlyDiskImage ? "externaldrive.fill" : "folder.fill")
                    )
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(project.containsOnlyBuildCache ? .brown : .secondary)

                    Text(project.name)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if project.runningCount > 0 {
                        Text("\(project.runningCount) running")
                            .font(.system(size: 8, weight: .semibold))
                            .textCase(.uppercase)
                            .foregroundStyle(.green)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.12), in: Capsule())
                    }

                    Spacer(minLength: 6)

                    Text(projectCounts(project))
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)

                    Text(Format.bytes(project.bytes))
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                docker.toggleProject(project)
            } label: {
                Image(systemName: docker.isFullySelected(project) ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(
                        docker.isFullySelected(project)
                            ? Brand.forge
                            : Color.secondary.opacity(0.5)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!project.resources.contains { $0.isSelectable })
            .help("Select every resource in \(project.name)")
        }
        .padding(.horizontal, 2)
    }

    private func projectCounts(_ project: DockerProject) -> String {
        let parts: [(DockerResourceKind, String)] = [
            (.container, "container"),
            (.image, "image"),
            (.volume, "volume"),
        ]

        let labels = parts.compactMap { kind, singular -> String? in
            let count = project.count(of: kind)

            guard count > 0 else {
                return nil
            }

            return "\(count) \(singular)\(count == 1 ? "" : "s")"
        }

        if labels.isEmpty, project.containsOnlyBuildCache {
            return project.resources.first?.subtitle ?? ""
        }

        if labels.isEmpty, project.containsOnlyDiskImage {
            return "Deletes every image, container and volume"
        }

        return labels.joined(separator: " · ")
    }

    private func resourceRow(_ resource: DockerResource) -> some View {
        let isSelected = docker.selected.contains(resource.id)
        let disabled = resource.isRunning

        return Button {
            docker.toggle(resource)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(
                        disabled
                            ? Color.secondary.opacity(0.25)
                            : (isSelected ? Brand.forge : Color.secondary.opacity(0.5))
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .background(isSelected ? Brand.forge.opacity(0.06) : Color.clear)
        .accessibilityLabel(
            disabled
                ? "\(resource.title) is running and cannot be selected"
                : (isSelected ? "Deselect \(resource.title)" : "Select \(resource.title)")
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.4)
        }
    }

    private func unavailableCard(_ message: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Docker is unavailable")
                .font(.system(size: 14, weight: .semibold))

            Text(
                message?.isEmpty == false
                    ? message!
                    : "Start Docker Desktop to see images, containers and volumes. The disk image below can be removed while Docker is closed."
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
        docker.scan?.resources.isEmpty == false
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
        case .diskImage:
            return .red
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
    @Published var collapsed: Set<String> = []

    private let scanner = DockerScanner()
    private var scanTask: Task<Void, Never>?
    private var watchdogTask: Task<Void, Never>?
    private var cleanTask: Task<Void, Never>?

    var selectedResources: [DockerResource] {
        scan?.resources.filter { selected.contains($0.id) } ?? []
    }

    var selectedBytes: Int64 {
        selectedResources.reduce(0) { $0 + $1.bytes }
    }

    var selectableResources: [DockerResource] {
        scan?.resources.filter(\.isSelectable) ?? []
    }

    var allSelectableSelected: Bool {
        let resources = selectableResources

        return !resources.isEmpty && resources.allSatisfy { selected.contains($0.id) }
    }

    func toggleExpanded(_ project: DockerProject) {
        if collapsed.contains(project.id) {
            collapsed.remove(project.id)
        } else {
            collapsed.insert(project.id)
        }
    }

    func isFullySelected(_ project: DockerProject) -> Bool {
        let resources = project.resources.filter(\.isSelectable)

        return !resources.isEmpty && resources.allSatisfy { selected.contains($0.id) }
    }

    func toggleProject(_ project: DockerProject) {
        let ids = project.resources.filter(\.isSelectable).map(\.id)

        guard !ids.isEmpty else {
            return
        }

        if ids.allSatisfy({ selected.contains($0) }) {
            selected.subtract(ids)
        } else {
            selected.formUnion(ids)
        }
    }

    func toggleAll() {
        if allSelectableSelected {
            selected = []
        } else {
            selected = Set(selectableResources.map(\.id))
        }
    }

    func refresh() {
        scanTask?.cancel()
        watchdogTask?.cancel()
        loading = true
        cleaning = false
        result = nil
        progress = 0
        let scanner = self.scanner

        // The Docker CLI can hang on an unresponsive daemon. Recover the view
        // even when the process never returns.
        watchdogTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 40_000_000_000)

            guard !Task.isCancelled, let self, self.loading else {
                return
            }

            self.loading = false
            self.scan = DockerScan(
                available: false,
                resources: [],
                error: "Docker did not respond in time. Open Docker Desktop and try again."
            )
        }

        scanTask = Task { [weak self] in
            let scan = await Task.detached(priority: .userInitiated) {
                scanner.scan()
            }.value

            guard !Task.isCancelled, let self else {
                return
            }

            self.watchdogTask?.cancel()
            self.scan = scan
            self.collapsed = []
            self.selected = Set(
                scan.resources
                    .filter { $0.kind == .image || $0.kind == .container }
                    .filter { !$0.isRunning }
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
