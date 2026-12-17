import Foundation
import HammerMenuCore
import SwiftUI

/// Disk cleanup for both editions. Blind cleanup clears caches, logs and build
/// leftovers without asking. The manual list lets the person open each
/// category and choose exactly what goes, including the Trash.
struct UtilitiesView: View {
    @ObservedObject var model: StatusModel

    private let brandIcons: [String: String] = [
        "opencode-temp": "opencode",
        "docker": "docker",
        "node-modules": "npm",
        "rust-targets": "rust",
        "jetbrains-old": "jetbrains",
        "claude-vm": "claude",
        "node-versions": "nodedotjs",
        "rust-toolchains": "rust",
    ]

    @StateObject private var cleanup = CleanupModel()
    @State private var route: Route = .home
    @State private var confirmManual = false
    @State private var categoryReturn: Route = .manual

    enum Route: Equatable {
        case home
        case blind
        case manual
        case category(String)
        case largeFiles
        case deviceHealth
        case uninstaller
        case startupItems
    }

    var body: some View {
        VStack(spacing: 0) {
            if route == .largeFiles {
                LargeFilesView(model: model, onBack: { route = .home })
            } else if case .category(let id) = route, id == "docker" {
                DockerView(model: model, onBack: { route = .manual })
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                        switch route {
                        case .home:
                            home
                        case .blind:
                            blind
                        case .manual:
                            manual
                        case .category(let id):
                            categoryDetail(id)
                        case .largeFiles:
                            EmptyView()
                        case .deviceHealth:
                            DeviceHealthView(model: model, onBack: { route = .home })
                        case .uninstaller:
                            UninstallerView(model: model, onBack: { route = .home })
                        case .startupItems:
                            StartupItemsView(model: model, onBack: { route = .home })
                        }
                    }
                    .frame(maxWidth: 720, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Layout.horizontal)
                    .padding(.vertical, 12)
                }

                if showsSelectionBar {
                    selectionBar
                }
            }
        }
        .confirmationDialog(
            "Clean the selected items?",
            isPresented: $confirmManual,
            titleVisibility: .visible
        ) {
            Button("Clean \(Format.bytes(selectedBytes))", role: .destructive) {
                cleanSelected()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "\(Format.count(selectedItems.count, "item")) will be removed permanently. Nothing is moved to the Trash."
            )
        }
        .onAppear {
            if cleanup.projection == nil, !cleanup.projecting {
                cleanup.project()
            }
        }
    }

    // MARK: - Home

    private var home: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Utilities")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))

                Text("Start with a light, safe pass or go deep and thorough.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            AccessCard()

            projectionCard

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 220), spacing: 12)],
                spacing: 12
            ) {
                UtilityTile(
                    eyebrow: "Cleanup",
                    headline: cleanup.projection.map { Format.bytes($0.lightBytes) } ?? "Light cleanup",
                    detail: "of junk to clean",
                    icon: "wand.and.stars",
                    glyph: "broom",
                    colors: [Brand.forge, Brand.forgeDeep]
                ) {
                    route = .blind
                    cleanup.scan(preset: .blind)
                }

                UtilityTile(
                    eyebrow: "Deep clean",
                    headline: cleanup.projection.map { Format.bytes($0.deepBytes) } ?? "Deep cleanup",
                    detail: "with a thorough pass",
                    icon: "wind",
                    glyph: "washer",
                    colors: [
                        Color(red: 0.72, green: 0.18, blue: 0.05),
                        Brand.forgeDeep,
                    ]
                ) {
                    route = .manual
                    cleanup.scan(preset: .manual)
                }

                UtilityTile(
                    eyebrow: "Large files",
                    headline: "Find files",
                    detail: "over 512 MB",
                    icon: "doc.text.magnifyingglass",
                    colors: [
                        Color(red: 0.16, green: 0.42, blue: 0.82),
                        Color(red: 0.07, green: 0.20, blue: 0.52),
                    ]
                ) {
                    route = .largeFiles
                }

                UtilityTile(
                    eyebrow: "Health",
                    headline: "Check health",
                    detail: "battery and storage",
                    icon: "waveform.path.ecg",
                    colors: [
                        Color(red: 0.10, green: 0.52, blue: 0.34),
                        Color(red: 0.03, green: 0.28, blue: 0.20),
                    ]
                ) {
                    route = .deviceHealth
                }

                UtilityTile(
                    eyebrow: "Uninstaller",
                    headline: "Review apps",
                    detail: "and their leftovers",
                    icon: "trash.slash",
                    colors: [
                        Color(red: 0.72, green: 0.12, blue: 0.22),
                        Color(red: 0.38, green: 0.04, blue: 0.12),
                    ]
                ) {
                    route = .uninstaller
                }

                UtilityTile(
                    eyebrow: "Startup",
                    headline: "Review agents",
                    detail: "that launch at login",
                    icon: "eyeglasses",
                    glyph: "spy",
                    colors: [
                        Color(red: 0.42, green: 0.22, blue: 0.72),
                        Color(red: 0.20, green: 0.08, blue: 0.38),
                    ]
                ) {
                    route = .startupItems
                }
            }

            Text("Files are removed permanently, not moved to the Trash. Nothing leaves this Mac.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Blind

    private var blind: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            backButton("Utilities") { route = .home }

            pageHeader(
                "Blind cleanup",
                "A light, safe pass over caches, logs and build leftovers older than a week."
            )

            if let result = cleanup.result {
                successCard(result, preset: .blind)
            } else if cleanup.scanning {
                scanningCard("Scanning caches, logs and build data…")
            } else if cleanup.cleaning {
                cleaningCard
            } else if let scan = cleanup.scan {
                if scan.bytes == 0 {
                    emptyCard("Nothing to clean", "Every cache and log is already tidy.") {
                        cleanup.scan(preset: .blind)
                    }
                } else {
                    totalCard(
                        bytes: scan.bytes,
                        caption: "ready to reclaim",
                        detail:
                            "\(Format.count(scan.itemCount, "item")) across \(Format.count(scan.categories.count, "category", "categories"))"
                    )

                    VStack(spacing: 0) {
                        ForEach(Array(scan.categories.enumerated()), id: \.element.id) { index, category in
                            categoryRow(
                                category,
                                isLast: index == scan.categories.count - 1
                            )
                        }
                    }
                    .background(cardBackground)

                    Button {
                        cleanup.clean(
                            items: scan.categories.flatMap(\.items),
                            preset: .blind
                        ) { result in
                            toast(result, preset: .blind)
                        }
                    } label: {
                        Label("Clean \(Format.bytes(scan.bytes))", systemImage: "sparkles")
                    }
                    .buttonStyle(UtilityPrimaryButtonStyle())

                    Text("Trash, simulators, Docker, node_modules, archives and personal files are never touched.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            } else {
                emptyCard("Ready when you are", "Scan to see what can be cleared.") {
                    cleanup.scan(preset: .blind)
                }
            }
        }
    }

    // MARK: - Manual

    private var manual: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            backButton("Utilities") { route = .home }

            pageHeader(
                "Manual cleanup",
                "A deep, thorough pass. Open a category to see what is inside before you select it."
            )

            if let result = cleanup.result {
                successCard(result, preset: .manual)
            } else if cleanup.scanning {
                scanningCard("Measuring every category, including simulators, Docker, node_modules and Rust builds…")
            } else if cleanup.cleaning {
                cleaningCard
            } else if let scan = cleanup.scan {
                if scan.categories.isEmpty {
                    emptyCard("Nothing to clean", "No reclaimable files were found.") {
                        cleanup.scan(preset: .manual)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(CleanupGroup.allCases, id: \.self) { group in
                            let categories = scan.categories.filter { $0.group == group }

                            if !categories.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(group.title.uppercased())
                                        .font(.system(size: 9, weight: .semibold))
                                        .tracking(0.6)
                                        .foregroundStyle(.tertiary)
                                        .padding(.horizontal, 2)

                                    VStack(spacing: 0) {
                                        ForEach(Array(categories.enumerated()), id: \.element.id) { index, category in
                                            manualRow(
                                                category,
                                                isLast: index == categories.count - 1
                                            )
                                        }
                                    }
                                    .background(cardBackground)
                                }
                            }
                        }
                    }

                    Text("Simulators, Docker, node_modules, build folders, old IDEs and toolchains, Xcode archives and Trash are only removed when you select them.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            } else {
                emptyCard("Ready when you are", "Scan to see every category.") {
                    cleanup.scan(preset: .manual)
                }
            }
        }
    }

    // MARK: - Category detail

    private func categoryDetail(_ id: String) -> some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            backButton(categoryReturn == .blind ? "Blind cleanup" : "Choose what to clean") {
                route = categoryReturn
            }

            if let category = cleanup.scan?.category(id) {
                pageHeader(category.title, category.detail)

                HStack(spacing: 8) {
                    Text("\(Format.count(category.items.count, "item")) · \(Format.bytes(category.bytes))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button(isCategorySelected(category) ? "Clear all" : "Select all") {
                        toggleCategory(category)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Brand.forge)
                }

                VStack(spacing: 0) {
                    ForEach(Array(category.items.enumerated()), id: \.element.id) { index, item in
                        itemRow(item, isLast: index == category.items.count - 1)
                    }
                }
                .background(cardBackground)
            } else {
                emptyCard("Category not found", "Scan again to refresh the list.") {
                    route = .manual
                }
            }
        }
    }

    private var projectionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Storage")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if cleanup.projecting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button {
                        cleanup.project()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Measure again")
                }
            }

            if let projection = cleanup.projection {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Format.bytes(projection.deepBytes))
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Brand.forge)

                    Text("reclaimable")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Text(projectionCaption(projection))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                projectionBar(projection)

                VStack(spacing: 6) {
                    projectionRow(
                        title: "Occupied",
                        tone: Color.primary.opacity(0.28),
                        bytes: occupiedBytes(projection),
                        total: projection.diskTotalBytes
                    )

                    projectionRow(
                        title: "Reclaimable",
                        tone: Brand.forge,
                        bytes: projection.deepBytes,
                        total: projection.diskTotalBytes
                    )

                    projectionRow(
                        title: "Free",
                        tone: .green.opacity(0.5),
                        bytes: projection.diskFreeBytes ?? 0,
                        total: projection.diskTotalBytes
                    )
                }

                Divider()
                    .opacity(0.4)

                VStack(spacing: 6) {
                    projectionRow(
                        title: "Light pass",
                        tone: .green,
                        bytes: projection.lightBytes,
                        total: projection.diskTotalBytes
                    )

                    projectionRow(
                        title: "Deep pass",
                        tone: Brand.forge,
                        bytes: projection.deepBytes,
                        total: projection.diskTotalBytes
                    )
                }
            } else if cleanup.projecting {
                Text("Measuring caches, logs and developer leftovers…")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Text("Measure how much this Mac can reclaim.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private func projectionCaption(_ projection: CleanupProjection) -> String {
        guard let total = projection.diskTotalBytes, total > 0 else {
            return "Up to \(Format.bytes(projection.deepBytes)) can be reclaimed."
        }

        let free = projection.diskFreeBytes.map(Format.bytes) ?? "unknown"

        return "\(percent(projection.deepBytes, total)) of \(Format.bytes(total)) · \(free) free"
    }

    private func occupiedBytes(_ projection: CleanupProjection) -> Int64 {
        guard let total = projection.diskTotalBytes,
              let free = projection.diskFreeBytes
        else {
            return 0
        }

        return max(0, total - free - projection.deepBytes)
    }

    private func projectionBar(_ projection: CleanupProjection) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let total = max(projection.diskTotalBytes ?? projection.deepBytes, 1)
            let occupied = occupiedBytes(projection)
            let free = projection.diskFreeBytes ?? 0
            let deepWidth = max(3, width * min(1, Double(projection.deepBytes) / Double(total)))
            let lightWidth = max(2, width * min(1, Double(projection.lightBytes) / Double(total)))
            let occupiedWidth = width * min(1, Double(occupied) / Double(total))
            let freeWidth = width * min(1, Double(free) / Double(total))

            HStack(spacing: 0) {
                if occupiedWidth > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.28))
                        .frame(width: occupiedWidth)
                }

                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Brand.forge)

                    Rectangle()
                        .fill(.green)
                        .frame(width: min(lightWidth, deepWidth))
                }
                .frame(width: deepWidth)

                if freeWidth > 0 {
                    Rectangle()
                        .fill(.green.opacity(0.35))
                        .frame(width: freeWidth)
                }
            }
            .frame(width: width, alignment: .leading)
            .clipShape(Capsule())
        }
        .frame(height: 8)
    }

    private func projectionRow(
        title: String,
        tone: Color,
        bytes: Int64,
        total: Int64?
    ) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(tone)
                .frame(width: 6, height: 6)

            Text(title)
                .font(.system(size: 10, weight: .medium))

            Spacer()

            Text(Format.bytes(bytes))
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()

            if let total, total > 0 {
                Text(percent(bytes, total))
                    .font(.system(size: 9))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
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

    // MARK: - Rows and cards

    private func categoryRow(_ category: CleanupCategory, isLast: Bool) -> some View {
        Button {
            categoryReturn = .blind
            route = .category(category.id)
        } label: {
            HStack(spacing: 10) {
                BrandIcon(slug: brandIcons[category.id], fallback: category.systemImage, size: 18)

                VStack(alignment: .leading, spacing: 1) {
                    Text(category.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)

                    Text(Format.count(category.items.count, "item"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                Text(Format.bytes(category.bytes))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            if !isLast {
                Divider().opacity(0.5)
            }
        }
    }

    private func manualRow(_ category: CleanupCategory, isLast: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                toggleCategory(category)
            } label: {
                Image(systemName: categorySelectionSymbol(category))
                    .font(.system(size: 15))
                    .foregroundStyle(
                        isCategorySelected(category) || isCategoryPartiallySelected(category)
                            ? Brand.forge
                            : Color.secondary.opacity(0.5)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(categorySelectionLabel(category))

            Button {
                categoryReturn = .manual
                route = .category(category.id)
            } label: {
                HStack(spacing: 10) {
                    BrandIcon(slug: brandIcons[category.id], fallback: category.systemImage, size: 18)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(category.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary)

                        Text(category.detail)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Text(Format.bytes(category.bytes))
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            if !isLast {
                Divider().opacity(0.5)
            }
        }
    }

    private func itemRow(_ item: CleanupItem, isLast: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                toggleItem(item)
            } label: {
                Image(
                    systemName: cleanup.selected.contains(item.id)
                        ? "checkmark.circle.fill"
                        : "circle"
                )
                .font(.system(size: 15))
                .foregroundStyle(
                    cleanup.selected.contains(item.id) ? Brand.forge : Color.secondary.opacity(0.5)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                cleanup.selected.contains(item.id) ? "Deselect \(item.title)" : "Select \(item.title)"
            )

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let note = item.note {
                    HStack(spacing: 3) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 8, weight: .semibold))

                        Text(note)
                            .font(.system(size: 9))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .foregroundStyle(.green)
                }
            }

            Spacer(minLength: 8)

            Text(Format.bytes(item.bytes))
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            if !isLast {
                Divider().opacity(0.4)
            }
        }
    }

    private func totalCard(bytes: Int64, caption: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Format.bytes(bytes))
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Brand.forge)

            Text(caption)
                .font(.system(size: 12, weight: .medium))

            Text(detail)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private func scanningCard(_ message: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)

            Text(message)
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

                Text("Cleaning…")
                    .font(.system(size: 12, weight: .medium))

                Spacer()

                Text("\(Int(cleanup.progress * 100))%")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Brand.forge)
            }

            ProgressView(value: cleanup.progress)
                .tint(Brand.forge)

            Text("Keep this window open until it finishes.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(cardBackground)
    }

    private func successCard(_ result: CleanupResult, preset: CleanupPreset) -> some View {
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
                            ? "\(Format.count(result.removedCount, "item")) removed, \(result.failedCount) could not be removed."
                            : "\(Format.count(result.removedCount, "item")) removed."
                    )
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }
            }

            Button {
                cleanup.scan(preset: preset)
            } label: {
                Label("Scan again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(UtilitySecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private func emptyCard(_ title: String, _ detail: String, action: @escaping () -> Void)
        -> some View
    {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))

            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Button(action: action) {
                Label("Scan again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(UtilitySecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private var selectionBar: some View {
        VStack(spacing: 0) {
            DividerLine()

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Format.count(selectedItems.count, "item")) selected")
                        .font(.system(size: 11, weight: .medium))

                    Text(Format.bytes(selectedBytes))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer()

                Button {
                    confirmManual = true
                } label: {
                    Label("Clean selected", systemImage: "trash")
                }
                .buttonStyle(UtilityPrimaryButtonStyle(compact: true))
                .disabled(selectedItems.isEmpty || cleanup.cleaning)
                .frame(width: 170)
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 10)
        }
        .background(.bar)
    }

    // MARK: - Helpers

    private var showsSelectionBar: Bool {
        guard case .manual = route else {
            if case .category = route {
                return true
            }

            return false
        }

        return cleanup.scan != nil && cleanup.result == nil && !cleanup.scanning
    }

    private var selectedItems: [CleanupItem] {
        guard let scan = cleanup.scan else {
            return []
        }

        return scan.categories
            .flatMap(\.items)
            .filter { cleanup.selected.contains($0.id) }
    }

    private var selectedBytes: Int64 {
        selectedItems.reduce(0) { $0 + $1.bytes }
    }

    private func isCategoryPartiallySelected(_ category: CleanupCategory) -> Bool {
        let selected = category.items.filter { cleanup.selected.contains($0.id) }.count

        return selected > 0 && selected < category.items.count
    }

    private func categorySelectionSymbol(_ category: CleanupCategory) -> String {
        if isCategorySelected(category) {
            return "checkmark.circle.fill"
        }

        if isCategoryPartiallySelected(category) {
            return "minus.circle.fill"
        }

        return "circle"
    }

    private func categorySelectionLabel(_ category: CleanupCategory) -> String {
        if isCategorySelected(category) {
            return "Deselect \(category.title)"
        }

        if isCategoryPartiallySelected(category) {
            return "Select all of \(category.title), partially selected"
        }

        return "Select \(category.title)"
    }

    private func isCategorySelected(_ category: CleanupCategory) -> Bool {
        !category.items.isEmpty && category.items.allSatisfy { cleanup.selected.contains($0.id) }
    }

    private func toggleCategory(_ category: CleanupCategory) {
        if isCategorySelected(category) {
            category.items.forEach { cleanup.selected.remove($0.id) }
        } else {
            category.items.forEach { cleanup.selected.insert($0.id) }
        }
    }

    private func toggleItem(_ item: CleanupItem) {
        if cleanup.selected.contains(item.id) {
            cleanup.selected.remove(item.id)
        } else {
            cleanup.selected.insert(item.id)
        }
    }

    private func cleanSelected() {
        let items = selectedItems

        guard !items.isEmpty else {
            return
        }

        cleanup.clean(items: items, preset: .manual) { result in
            toast(result, preset: .manual)
        }
    }

    private func toast(_ result: CleanupResult, preset: CleanupPreset) {
        let detail: String

        if result.failedCount > 0 {
            detail = "\(result.failedCount) items could not be removed."
        } else if preset == .blind {
            detail = "Caches, logs and build data are cleared."
        } else {
            detail = "The selected items are gone."
        }

        model.showToast(
            title: "Freed \(Format.bytes(result.removedBytes))",
            detail: detail,
            kind: result.removedCount > 0 ? .success : .error
        )
    }

    private func backButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .bold))

                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(Brand.forge)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pageHeader(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 16, weight: .semibold, design: .rounded))

            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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

// MARK: - Cards and buttons

private struct UtilityTile: View {
    let eyebrow: String
    let headline: String
    let detail: String
    let icon: String
    var glyph: String? = nil
    let colors: [Color]
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(eyebrow)
                    .font(.system(size: 9, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.72))

                Spacer(minLength: 6)

                Text(headline)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)

                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .padding(.trailing, 20)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
            .background(
                LinearGradient(
                    colors: colors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(alignment: .bottomTrailing) {
                if let glyph {
                    BrandIcon(
                        slug: glyph,
                        fallback: icon,
                        size: 74,
                        tint: .white.opacity(0.14)
                    )
                    .offset(x: -4, y: 8)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 62, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.12))
                        .offset(x: 10, y: 14)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.10), lineWidth: 0.8)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct UtilityPrimaryButtonStyle: ButtonStyle {
    var compact = false

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11 : 12, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 7 : 9)
            .padding(.horizontal, 12)
            .background(
                LinearGradient(
                    colors: [Brand.forge, Brand.forgeDeep],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
    }
}

struct UtilitySecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Brand.forge)
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .background(Brand.forge.opacity(configuration.isPressed ? 0.18 : 0.10), in: Capsule())
    }
}

// MARK: - Model

struct CleanupProjection: Equatable {
    let lightBytes: Int64
    let deepBytes: Int64
    let diskTotalBytes: Int64?
    let diskFreeBytes: Int64?
}

@MainActor
final class CleanupModel: ObservableObject {
    @Published private(set) var scan: CleanupScan?
    @Published private(set) var scanning = false
    @Published private(set) var cleaning = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var result: CleanupResult?
    @Published private(set) var projection: CleanupProjection?
    @Published private(set) var projecting = false
    @Published var selected: Set<String> = []

    private let scanner = CleanupScanner()
    private var scanTask: Task<Void, Never>?
    private var cleanTask: Task<Void, Never>?

    func project() {
        guard !projecting else {
            return
        }

        projecting = true
        let scanner = self.scanner

        Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                (
                    scanner.scan(preset: .blind).bytes,
                    scanner.scan(preset: .manual).bytes
                )
            }.value

            guard let self else {
                return
            }

            let space = DiskSpace.current()

            self.projection = CleanupProjection(
                lightBytes: result.0,
                deepBytes: result.1,
                diskTotalBytes: space?.totalBytes,
                diskFreeBytes: space?.freeBytes
            )
            self.projecting = false
        }
    }

    func scan(preset: CleanupPreset) {
        scanTask?.cancel()
        scanning = true
        cleaning = false
        result = nil
        progress = 0
        let scanner = self.scanner

        scanTask = Task { [weak self] in
            let scan = await Task.detached(priority: .userInitiated) {
                scanner.scan(preset: preset)
            }.value

            guard !Task.isCancelled, let self else {
                return
            }

            self.scan = scan
            self.selected = Set(
                scan.categories
                    .filter(\.isBlindSafe)
                    .flatMap { $0.items.map(\.id) }
            )
            self.scanning = false
        }
    }

    func clean(
        items: [CleanupItem],
        preset: CleanupPreset,
        onFinish: @escaping (CleanupResult) -> Void
    ) {
        guard !items.isEmpty, !cleaning else {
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
                scanner.clean(items, progress: progressHandler)
            }.value

            guard let self else {
                return
            }

            self.cleaning = false
            self.progress = 1
            self.result = result
            self.scan = nil
            self.selected = []
            self.project()
            onFinish(result)
        }
    }
}
