import AppKit
import Foundation
import HammerMenuCore
import SwiftUI

struct LargeFilesView: View {
    @ObservedObject var model: StatusModel
    let onBack: () -> Void

    @StateObject private var files = LargeFilesModel()
    @State private var confirmRemove = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                    backButton
                    header
                    thresholdPicker
                    content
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
            if files.scan == nil, !files.scanning {
                files.refresh()
            }
        }
        .confirmationDialog(
            "Remove the selected files?",
            isPresented: $confirmRemove,
            titleVisibility: .visible
        ) {
            Button("Remove \(Format.bytes(files.selectedBytes))", role: .destructive) {
                files.remove { result in
                    model.showToast(
                        title: "Freed \(Format.bytes(result.removedBytes))",
                        detail: result.failedCount > 0
                            ? "\(result.failedCount) files could not be removed."
                            : "The selected files are gone.",
                        kind: result.removedCount > 0 ? .success : .error
                    )
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "\(Format.count(files.selectedFiles.count, "file")) will be deleted permanently. Nothing is moved to the Trash."
            )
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
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("Large files")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))

                Text("Find the heavy hitters")
                    .font(.system(size: 8, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.4)
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.blue.opacity(0.12), in: Capsule())
            }

            Text("The biggest files in your home folder, outside the folders cleanup already owns.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var thresholdPicker: some View {
        HStack(spacing: 4) {
            ForEach(LargeFileScanner.thresholds, id: \.self) { value in
                Button {
                    files.setThreshold(value)
                } label: {
                    Text(LargeFileScanner.thresholdLabel(value))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(files.threshold == value ? .white : .secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            files.threshold == value
                                ? AnyShapeStyle(
                                    LinearGradient(
                                        colors: [Brand.forge, Brand.forgeDeep],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                : AnyShapeStyle(Color.clear),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if let scan = files.scan, !files.scanning {
                Text("\(Format.count(scan.files.count, "file")) found")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.05), in: Capsule())
    }

    @ViewBuilder
    private var content: some View {
        if files.removing {
            removingCard
        } else if let result = files.result {
            successCard(result)
        } else if files.scanning {
            scanningCard
        } else if let scan = files.scan {
            if scan.files.isEmpty {
                emptyCard
            } else {
                hero(scan)
                distribution(scan)
                fileList(scan)
            }
        } else {
            emptyCard
        }
    }

    private func hero(_ scan: LargeFileScan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(Format.bytes(scan.bytes))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)

                Spacer()

                Text(Format.count(scan.files.count, "file"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.16), in: Capsule())
            }

            Text("in files over \(LargeFileScanner.thresholdLabel(scan.minimumBytes))")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.82))

            if let total = DiskSpace.current()?.totalBytes, total > 0 {
                Text("\(percent(scan.bytes, total)) of your \(Format.bytes(total)) disk")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Brand.forge, Brand.forgeDeep],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(alignment: .topTrailing) {
            Circle()
                .fill(.white.opacity(0.12))
                .frame(width: 130, height: 130)
                .offset(x: 45, y: -55)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Brand.forge.opacity(0.28), radius: 18, y: 8)
    }

    private func distribution(_ scan: LargeFileScan) -> some View {
        let kinds = LargeFileKind.allCases.filter { scan.bytes(for: $0) > 0 }

        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(kinds, id: \.self) { kind in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(color(for: kind))
                            .frame(
                                width: max(
                                    4,
                                    geometry.size.width
                                        * CGFloat(scan.bytes(for: kind))
                                        / CGFloat(max(scan.bytes, 1))
                                )
                            )
                    }
                }
            }
            .frame(height: 8)

            HStack(spacing: 12) {
                ForEach(kinds, id: \.self) { kind in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(color(for: kind))
                            .frame(width: 6, height: 6)

                        Text(kind.title)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)

                        Text(Format.bytes(scan.bytes(for: kind)))
                            .font(.system(size: 9, weight: .semibold))
                            .monospacedDigit()
                    }
                }
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private func fileList(_ scan: LargeFileScan) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Files")
                    .font(.system(size: 11, weight: .semibold))

                Spacer()

                Button(files.selected.count == scan.files.count ? "Clear all" : "Select all") {
                    files.toggleAll()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Brand.forge)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .overlay(alignment: .bottom) {
                Divider().opacity(0.5)
            }

            ForEach(Array(scan.files.enumerated()), id: \.element.id) { index, file in
                fileRow(file, isLast: index == scan.files.count - 1)
            }
        }
        .background(cardBackground)
    }

    private func fileRow(_ file: LargeFile, isLast: Bool) -> some View {
        let isSelected = files.selected.contains(file.id)

        return HStack(spacing: 10) {
            Button {
                files.toggle(file)
            } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(isSelected ? Brand.forge : Color.secondary.opacity(0.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isSelected ? "Deselect \(file.name)" : "Select \(file.name)")

            Image(systemName: file.kind.systemImage)
                .font(.system(size: 12))
                .foregroundStyle(color(for: file.kind))
                .frame(width: 30, height: 30)
                .background(
                    color(for: file.kind).opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(file.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(file.directory)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 1) {
                Text(Format.bytes(file.bytes))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()

                if let modified = file.modifiedAt {
                    Text(modified, style: .date)
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Reveal in Finder")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            if !isLast {
                Divider().opacity(0.4)
            }
        }
    }

    private var scanningCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)

                Text("Looking for files over \(LargeFileScanner.thresholdLabel(files.threshold))…")
                    .font(.system(size: 12, weight: .medium))
            }

            Text("This can take a moment on a large home folder.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private var removingCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)

                Text("Removing files…")
                    .font(.system(size: 12, weight: .medium))

                Spacer()

                Text("\(Int(files.progress * 100))%")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Brand.forge)
            }

            ProgressView(value: files.progress)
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
                    Text("Freed \(Format.bytes(result.removedBytes))")
                        .font(.system(size: 15, weight: .semibold))

                    Text(
                        result.failedCount > 0
                            ? "\(Format.count(result.removedCount, "file")) removed, \(result.failedCount) could not be removed."
                            : "\(Format.count(result.removedCount, "file")) removed."
                    )
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }
            }

            Button {
                files.refresh()
            } label: {
                Label("Scan again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(UtilitySecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No large files")
                .font(.system(size: 14, weight: .semibold))

            Text("Nothing over \(LargeFileScanner.thresholdLabel(files.threshold)) was found in your home folder.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Button {
                files.refresh()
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
        files.scan != nil && files.result == nil && !files.scanning && !files.removing
    }

    private var selectionBar: some View {
        VStack(spacing: 0) {
            DividerLine()

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Format.count(files.selectedFiles.count, "file")) selected")
                        .font(.system(size: 11, weight: .medium))

                    Text(Format.bytes(files.selectedBytes))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer()

                Button {
                    confirmRemove = true
                } label: {
                    Label("Remove selected", systemImage: "trash")
                }
                .buttonStyle(UtilityPrimaryButtonStyle(compact: true))
                .disabled(files.selectedFiles.isEmpty || files.removing)
                .frame(width: 190)
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 10)
        }
        .background(.bar)
    }

    private func color(for kind: LargeFileKind) -> Color {
        switch kind {
        case .video:
            return .purple
        case .archive:
            return .blue
        case .diskImage:
            return .orange
        case .document:
            return .green
        case .other:
            return .gray
        }
    }

    private func percent(_ bytes: Int64, _ total: Int64) -> String {
        guard total > 0 else {
            return "0%"
        }

        let value = Double(bytes) / Double(total) * 100

        if value > 0, value < 0.1 {
            return "<0.1%"
        }

        return String(format: "%.1f%%", value)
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
final class LargeFilesModel: ObservableObject {
    @Published private(set) var scan: LargeFileScan?
    @Published private(set) var scanning = false
    @Published private(set) var removing = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var result: CleanupResult?
    @Published var selected: Set<String> = []
    @Published var threshold: Int64 = 1024 * 1024 * 1024

    private let scanner = LargeFileScanner()
    private var scanTask: Task<Void, Never>?
    private var removeTask: Task<Void, Never>?

    var selectedFiles: [LargeFile] {
        guard let scan else {
            return []
        }

        return scan.files.filter { selected.contains($0.id) }
    }

    var selectedBytes: Int64 {
        selectedFiles.reduce(0) { $0 + $1.bytes }
    }

    func refresh() {
        scanTask?.cancel()
        scanning = true
        removing = false
        result = nil
        progress = 0
        selected = []
        let scanner = self.scanner
        let threshold = self.threshold

        scanTask = Task { [weak self] in
            let scan = await Task.detached(priority: .userInitiated) {
                scanner.scan(minimumBytes: threshold)
            }.value

            guard !Task.isCancelled, let self else {
                return
            }

            self.scan = scan
            self.scanning = false
        }
    }

    func setThreshold(_ value: Int64) {
        guard threshold != value else {
            return
        }

        threshold = value
        refresh()
    }

    func toggle(_ file: LargeFile) {
        if selected.contains(file.id) {
            selected.remove(file.id)
        } else {
            selected.insert(file.id)
        }
    }

    func toggleAll() {
        guard let scan else {
            return
        }

        if selected.count == scan.files.count {
            selected = []
        } else {
            selected = Set(scan.files.map(\.id))
        }
    }

    func remove(onFinish: @escaping (CleanupResult) -> Void) {
        let files = selectedFiles

        guard !files.isEmpty, !removing else {
            return
        }

        removeTask?.cancel()
        removing = true
        progress = 0
        result = nil
        let scanner = self.scanner
        let progressHandler: @Sendable (Double) -> Void = { [weak self] value in
            Task { @MainActor in
                self?.progress = value
            }
        }

        removeTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                scanner.remove(files, progress: progressHandler)
            }.value

            guard let self else {
                return
            }

            self.removing = false
            self.progress = 1
            self.result = result
            self.scan = nil
            self.selected = []
            onFinish(result)
        }
    }
}
