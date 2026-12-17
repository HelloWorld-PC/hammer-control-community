import AppKit
import HammerMenuCore
import SwiftUI

struct UninstallerView: View {
    @ObservedObject var model: StatusModel
    let onBack: () -> Void

    @StateObject private var apps = UninstallerModel()
    @State private var selected: InstalledApp?
    @State private var query = ""

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                    if let selected {
                        detail(for: selected)
                    } else {
                        list
                    }
                }
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Layout.horizontal)
                .padding(.vertical, 12)
            }

            if let selected, showsBar {
                selectionBar(for: selected)
            }
        }
        .onAppear {
            if apps.apps.isEmpty, !apps.scanning {
                apps.scan()
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            backButton("Utilities", action: onBack)
            header

            searchField

            if apps.scanning {
                scanningCard
            } else if apps.apps.isEmpty {
                emptyCard("No apps found", "No apps were found in Applications.") {
                    apps.scan()
                }
            } else if filteredApps.isEmpty {
                emptyCard("No matches", "No app matches \"\(query)\".") {
                    query = ""
                }
            } else {
                appList
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("Uninstaller")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))

                Text("Apps and leftovers")
                    .font(.system(size: 8, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.4)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.red.opacity(0.12), in: Capsule())
            }

            Text("Remove an app and the files it leaves behind. Review every item first.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)

            TextField("Search apps", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 11))

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
    }

    private var appList: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(filteredApps.enumerated()), id: \.element.id) { index, app in
                appRow(app, isLast: index == filteredApps.count - 1)
            }
        }
        .background(cardBackground)
    }

    private func appRow(_ app: InstalledApp, isLast: Bool) -> some View {
        Button {
            selected = app
            apps.open(app)
        } label: {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                    .resizable()
                    .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(app.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if app.isSystem {
                            Text("Apple")
                                .font(.system(size: 7, weight: .semibold))
                                .textCase(.uppercase)
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.orange.opacity(0.12), in: Capsule())
                        }
                    }

                    Text(app.bundleID ?? "No bundle identifier")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 1) {
                    if let bytes = apps.size(for: app) {
                        Text(Format.bytes(bytes))
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                    } else {
                        Text("Measuring…")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }

                    if let version = app.version {
                        Text("v\(version)")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onAppear {
            apps.measure(app)
        }
        .overlay(alignment: .bottom) {
            if !isLast {
                Divider().opacity(0.4)
            }
        }
    }

    @ViewBuilder
    private func detail(for app: InstalledApp) -> some View {
        backButton("Apps") {
            selected = nil
            apps.close()
        }

        appHeader(app)

        if app.isSystem {
            warningCard(
                title: "Apple app",
                detail: "Removing an Apple app can break macOS features that depend on it.",
                tone: .orange
            )
        }

        if apps.running {
            runningCard(app)
        }

        if apps.planning {
            planningCard
        } else if let result = apps.result {
            successCard(result, app: app)
        } else if let plan = apps.plan {
            leftovers(plan)
        } else {
            emptyCard("Nothing to remove", "No leftovers were found for this app.") {
                apps.open(app)
            }
        }
    }

    private func appHeader(_ app: InstalledApp) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                .resizable()
                .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .lineLimit(1)

                Text(app.bundleID ?? "No bundle identifier")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 6) {
                    if let version = app.version {
                        Text("Version \(version)")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }

                    Text(apps.size(for: app).map(Format.bytes) ?? "Measuring…")
                        .font(.system(size: 9, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Brand.forge)
                }
            }

            Spacer()
        }
        .padding(14)
        .background(cardBackground)
    }

    private func leftovers(_ plan: AppUninstallPlan) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Leftovers")
                        .font(.system(size: 11, weight: .semibold))

                    Text(
                        plan.leftovers.isEmpty
                            ? "No leftovers found. Only the app bundle will be removed."
                            : "\(Format.count(plan.leftovers.count, "item")) found in your Library."
                    )
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                }

                Spacer()

                if !plan.leftovers.isEmpty {
                    Button(apps.selected.count == plan.leftovers.count ? "Clear all" : "Select all") {
                        apps.toggleAll()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Brand.forge)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .overlay(alignment: .bottom) {
                Divider().opacity(0.5)
            }

            if plan.leftovers.isEmpty {
                Text("The app bundle is always removed. Nothing else was found.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            } else {
                ForEach(Array(plan.leftovers.enumerated()), id: \.element.id) { index, leftover in
                    leftoverRow(leftover, isLast: index == plan.leftovers.count - 1)
                }
            }
        }
        .background(cardBackground)
    }

    private func leftoverRow(_ leftover: AppLeftover, isLast: Bool) -> some View {
        let isSelected = apps.selected.contains(leftover.id)

        return HStack(spacing: 10) {
            Button {
                apps.toggle(leftover.id)
            } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(isSelected ? Brand.forge : Color.secondary.opacity(0.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isSelected ? "Deselect \(leftover.title)" : "Select \(leftover.title)")

            VStack(alignment: .leading, spacing: 1) {
                Text(leftover.title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(leftover.kind)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 8)

            Text(Format.bytes(leftover.bytes))
                .font(.system(size: 10, weight: .semibold))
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

    private func runningCard(_ app: InstalledApp) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 1) {
                Text("\(app.name) is running")
                    .font(.system(size: 11, weight: .semibold))

                Text("Quit it before removing the app.")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Quit app") {
                apps.quit(app)
            }
            .buttonStyle(UtilitySecondaryButtonStyle())
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.25), lineWidth: 0.8)
        )
    }

    private func warningCard(title: String, detail: String, tone: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(tone)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))

                Text(detail)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(tone.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private var planningCard: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)

            Text("Looking for leftovers…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private func successCard(_ result: CleanupResult, app: InstalledApp) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.green)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Removed \(app.name)")
                        .font(.system(size: 15, weight: .semibold))

                    Text(
                        result.failedCount > 0
                            ? "\(Format.count(result.removedCount, "item")) removed, \(result.failedCount) could not be removed."
                            : "\(Format.count(result.removedCount, "item")) removed and \(Format.bytes(result.removedBytes)) freed."
                    )
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }
            }

            Button {
                selected = nil
                apps.close()
                apps.scan()
            } label: {
                Label("Back to apps", systemImage: "chevron.left")
            }
            .buttonStyle(UtilitySecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private var scanningCard: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)

            Text("Reading installed apps…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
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
                Label("Try again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(UtilitySecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private var showsBar: Bool {
        apps.plan != nil && !apps.planning && apps.result == nil && !apps.removing
    }

    private func selectionBar(for app: InstalledApp) -> some View {
        VStack(spacing: 0) {
            DividerLine()

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Format.count(apps.selected.count, "leftover")) selected")
                        .font(.system(size: 11, weight: .medium))

                    Text(Format.bytes(apps.selectedBytes + app.bytes))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer()

                Button {
                    apps.confirmRemove = true
                } label: {
                    Label("Remove \(app.name)", systemImage: "trash")
                }
                .buttonStyle(UtilityPrimaryButtonStyle(compact: true))
                .disabled(apps.removing || apps.running)
                .frame(width: 190)
            }
            .padding(.horizontal, Layout.horizontal)
            .padding(.vertical, 10)
        }
        .background(.bar)
        .confirmationDialog(
            "Remove \(app.name)?",
            isPresented: $apps.confirmRemove,
            titleVisibility: .visible
        ) {
            Button("Remove app and data", role: .destructive) {
                apps.remove(app: app) { result in
                    model.showToast(
                        title: "Removed \(app.name)",
                        detail: result.failedCount > 0
                            ? "\(result.failedCount) items could not be removed."
                            : "\(Format.bytes(result.removedBytes)) freed.",
                        kind: result.removedCount > 0 ? .success : .error
                    )
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "The app and \(Format.count(apps.selected.count, "selected leftover")) will be deleted permanently. Nothing is moved to the Trash."
            )
        }
    }

    private var filteredApps: [InstalledApp] {
        guard !query.isEmpty else {
            return apps.apps
        }

        return apps.apps.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || ($0.bundleID?.localizedCaseInsensitiveContains(query) ?? false)
        }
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
final class UninstallerModel: ObservableObject {
    @Published private(set) var apps: [InstalledApp] = []
    @Published private(set) var scanning = false
    @Published private(set) var sizes: [String: Int64] = [:]
    @Published private(set) var measuring: Set<String> = []
    @Published private(set) var planning = false
    @Published private(set) var plan: AppUninstallPlan?
    @Published private(set) var removing = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var result: CleanupResult?
    @Published private(set) var running = false
    @Published var selected: Set<String> = []
    @Published var confirmRemove = false

    private let uninstaller = AppUninstaller()
    private var scanTask: Task<Void, Never>?
    private var planTask: Task<Void, Never>?
    private var removeTask: Task<Void, Never>?
    private var runningTask: Task<Void, Never>?

    var selectedBytes: Int64 {
        guard let plan else {
            return 0
        }

        return plan.leftovers
            .filter { selected.contains($0.id) }
            .reduce(0) { $0 + $1.bytes }
    }

    func scan() {
        scanTask?.cancel()
        scanning = true
        let uninstaller = self.uninstaller

        scanTask = Task { [weak self] in
            let apps = await Task.detached(priority: .userInitiated) {
                uninstaller.installedApps(includeSizes: false)
            }.value

            guard !Task.isCancelled, let self else {
                return
            }

            self.apps = apps
            self.scanning = false
        }
    }

    func size(for app: InstalledApp) -> Int64? {
        sizes[app.id]
    }

    func measure(_ app: InstalledApp) {
        guard sizes[app.id] == nil, !measuring.contains(app.id) else {
            return
        }

        measuring.insert(app.id)
        let uninstaller = self.uninstaller

        Task { [weak self] in
            let bytes = await Task.detached(priority: .utility) {
                uninstaller.size(of: app)
            }.value

            guard let self else {
                return
            }

            self.sizes[app.id] = bytes
            self.measuring.remove(app.id)
        }
    }

    func open(_ app: InstalledApp) {
        planTask?.cancel()
        planning = true
        plan = nil
        result = nil
        progress = 0
        selected = []
        let uninstaller = self.uninstaller

        measure(app)
        refreshRunning(app)

        planTask = Task { [weak self] in
            let plan = await Task.detached(priority: .userInitiated) {
                uninstaller.plan(for: app)
            }.value

            guard !Task.isCancelled, let self else {
                return
            }

            self.plan = plan
            self.selected = Set(plan.leftovers.map(\.id))
            self.planning = false
        }
    }

    func close() {
        planTask?.cancel()
        removeTask?.cancel()
        runningTask?.cancel()
        plan = nil
        result = nil
        progress = 0
        selected = []
        running = false
    }

    func toggle(_ id: String) {
        if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
    }

    func toggleAll() {
        guard let plan else {
            return
        }

        if selected.count == plan.leftovers.count {
            selected = []
        } else {
            selected = Set(plan.leftovers.map(\.id))
        }
    }

    func quit(_ app: InstalledApp) {
        guard let bundleID = app.bundleID else {
            return
        }

        NSWorkspace.shared.runningApplications
            .filter { $0.bundleIdentifier == bundleID }
            .forEach { $0.terminate() }

        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            self?.refreshRunning(app)
        }
    }

    func remove(app: InstalledApp, onFinish: @escaping (CleanupResult) -> Void) {
        guard let plan, !removing else {
            return
        }

        let leftovers = plan.leftovers.filter { selected.contains($0.id) }
        removeTask?.cancel()
        removing = true
        progress = 0
        result = nil
        let uninstaller = self.uninstaller
        let progressHandler: @Sendable (Double) -> Void = { [weak self] value in
            Task { @MainActor in
                self?.progress = value
            }
        }

        removeTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                uninstaller.remove(
                    app: app,
                    leftovers: leftovers,
                    progress: progressHandler
                )
            }.value

            guard let self else {
                return
            }

            self.removing = false
            self.progress = 1
            self.result = result
            self.plan = nil
            self.selected = []
            onFinish(result)
        }
    }

    private func refreshRunning(_ app: InstalledApp) {
        runningTask?.cancel()

        guard let bundleID = app.bundleID else {
            running = false
            return
        }

        running = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == bundleID
        }
    }
}
