import AppKit
import HammerMenuCore
import SwiftUI

struct StartupItemsView: View {
    @ObservedObject var model: StatusModel
    let onBack: () -> Void

    @StateObject private var startup = StartupItemsModel()
    @State private var query = ""
    @State private var filter: Filter = .user

    enum Filter: String, CaseIterable, Identifiable {
        case user = "User"
        case system = "System"
        case apple = "Apple"
        case all = "All"

        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            backButton
            header
            filterPicker
            searchField

            if startup.loading {
                loadingCard
            } else if filteredItems.isEmpty {
                emptyCard
            } else {
                sections
            }

            footer
        }
        .onAppear {
            if startup.items.isEmpty, !startup.loading {
                startup.refresh()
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
                    Text("Startup items")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))

                    Text("Agents and daemons")
                        .font(.system(size: 8, weight: .semibold))
                        .textCase(.uppercase)
                        .tracking(0.4)
                        .foregroundStyle(.purple)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.purple.opacity(0.12), in: Capsule())
                }

                Text("See what launches with your Mac and turn off user agents you no longer need.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button {
                startup.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Read again")
            .disabled(startup.loading)
        }
    }

    private var filterPicker: some View {
        HStack(spacing: 4) {
            ForEach(Filter.allCases) { item in
                Button {
                    filter = item
                } label: {
                    Text(item.rawValue)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(filter == item ? .white : .secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            filter == item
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

            if !startup.items.isEmpty {
                Text("\(Format.count(filteredItems.count, "item"))")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.05), in: Capsule())
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)

            TextField("Search labels or programs", text: $query)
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

    private var sections: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(visibleScopes, id: \.self) { scope in
                let items = filteredItems.filter { $0.scope == scope }

                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(scope.title.uppercased())
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(.tertiary)

                            Spacer()

                            Text("\(items.count)")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 2)

                        VStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                itemRow(item, isLast: index == items.count - 1)
                            }
                        }
                        .background(cardBackground)
                    }
                }
            }
        }
    }

    private func itemRow(_ item: StartupItem, isLast: Bool) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: icon(for: item))
                .resizable()
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.label)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(item.program ?? "No program path")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 4) {
                    if item.runAtLoad {
                        pill("Run at load", tone: .blue)
                    }

                    if item.keepAlive {
                        pill("Keep alive", tone: .purple)
                    }

                    if !item.isEnabled {
                        pill("Disabled", tone: .gray)
                    }
                }
            }

            Spacer(minLength: 8)

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.plistURL])
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Reveal in Finder")

            if item.scope.isUserLevel {
                Toggle(
                    "",
                    isOn: Binding(
                        get: { item.isEnabled },
                        set: { value in
                            startup.setEnabled(item, enabled: value) { success in
                                if success {
                                    model.showToast(
                                        title: value ? "Enabled \(item.label)" : "Disabled \(item.label)",
                                        detail: value
                                            ? "The agent will start with your next login."
                                            : "The agent will not start until you enable it again.",
                                        kind: .success
                                    )
                                } else {
                                    model.showToast(
                                        title: "Could not change \(item.label)",
                                        detail: "launchctl did not accept the change.",
                                        kind: .error
                                    )
                                }
                            }
                        }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .disabled(startup.toggling.contains(item.id))
            } else {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .help("System items need an administrator")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            if !isLast {
                Divider().opacity(0.4)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Only user agents can be toggled here. System and Apple items need an administrator.")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                if let url = URL(
                    string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
                ) {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                Label("Open Login Items", systemImage: "arrow.up.forward.app")
            }
            .buttonStyle(UtilitySecondaryButtonStyle())
        }
    }

    private var loadingCard: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)

            Text("Reading startup items…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No startup items")
                .font(.system(size: 14, weight: .semibold))

            Text(
                query.isEmpty
                    ? "Nothing matches this filter. Try System or Apple."
                    : "No item matches \"\(query)\"."
            )
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            Button {
                query = ""
                filter = .all
            } label: {
                Label("Show all", systemImage: "line.3.horizontal.decrease.circle")
            }
            .buttonStyle(UtilitySecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private var filteredItems: [StartupItem] {
        startup.items.filter { item in
            let matchesFilter: Bool

            switch filter {
            case .user:
                matchesFilter = item.scope == .userAgent
            case .system:
                matchesFilter = item.scope == .systemAgent || item.scope == .systemDaemon
            case .apple:
                matchesFilter = item.scope.isApple
            case .all:
                matchesFilter = true
            }

            guard matchesFilter else {
                return false
            }

            guard !query.isEmpty else {
                return true
            }

            return item.label.localizedCaseInsensitiveContains(query)
                || (item.program?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var visibleScopes: [StartupScope] {
        StartupScope.allCases.filter { scope in
            filteredItems.contains { $0.scope == scope }
        }
    }

    private func icon(for item: StartupItem) -> NSImage {
        guard let program = item.program else {
            return NSWorkspace.shared.icon(for: .application)
        }

        var url = URL(fileURLWithPath: program)

        while url.path != "/" {
            if url.pathExtension == "app" {
                return NSWorkspace.shared.icon(forFile: url.path)
            }

            url.deleteLastPathComponent()
        }

        return NSWorkspace.shared.icon(forFile: program)
    }

    private func pill(_ text: String, tone: Color) -> some View {
        Text(text)
            .font(.system(size: 7, weight: .semibold))
            .textCase(.uppercase)
            .tracking(0.3)
            .foregroundStyle(tone)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(tone.opacity(0.12), in: Capsule())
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
final class StartupItemsModel: ObservableObject {
    @Published private(set) var items: [StartupItem] = []
    @Published private(set) var loading = false
    @Published private(set) var toggling: Set<String> = []

    private let reader = StartupItemsReader()
    private let controller = StartupItemsController()
    private var task: Task<Void, Never>?

    func refresh() {
        task?.cancel()
        loading = true
        let reader = self.reader

        task = Task { [weak self] in
            let items = await Task.detached(priority: .userInitiated) {
                reader.items()
            }.value

            guard !Task.isCancelled, let self else {
                return
            }

            self.items = items
            self.loading = false
        }
    }

    func setEnabled(
        _ item: StartupItem,
        enabled: Bool,
        onFinish: @escaping (Bool) -> Void
    ) {
        guard !toggling.contains(item.id) else {
            return
        }

        toggling.insert(item.id)
        let controller = self.controller

        Task { [weak self] in
            let success = await Task.detached(priority: .userInitiated) {
                controller.setEnabled(item, enabled: enabled)
            }.value

            guard let self else {
                return
            }

            self.toggling.remove(item.id)
            onFinish(success)

            if success {
                self.refresh()
            }
        }
    }
}
