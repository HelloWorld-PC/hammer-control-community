import SwiftUI

struct ContentView: View {
    @ObservedObject var model: StatusModel

    @State private var tab: Tab = .overview
    @State private var route: Route = .main

    enum Tab: String, CaseIterable, Identifiable {
        case overview
        case updates
        case activity

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview: return "Overview"
            case .updates: return "Updates"
            case .activity: return "Activity"
            }
        }
    }

    enum Route {
        case main
        case settings
        case about
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            switch route {
            case .settings:
                SettingsView(model: model) { route = .main }
            case .about:
                AboutView { route = .main }
            case .main:
                tabBar
                content
                Divider()
                actionBar
            }

            Divider()
            footer
        }
        .frame(width: 390)
    }

    private var header: some View {
        HStack(spacing: 9) {
            BrandMark(size: 24)

            VStack(alignment: .leading, spacing: 0) {
                Text(Brand.name)
                    .font(.system(size: 12, weight: .semibold))

                Text(subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if model.loading {
                ProgressView()
                    .controlSize(.small)
            }

            Button {
                model.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .help("Refresh status")
            .disabled(model.loading || model.running)

            Menu {
                menu
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 12))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("More")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var subtitle: String {
        if model.loading {
            return "Checking…"
        }

        if let status = model.status {
            if status.pendingCount == 0 {
                return "Up to date · v\(Brand.version)"
            }

            return "\(Format.count(status.pendingCount, "update")) ready · v\(Brand.version)"
        }

        return "Open engine · v\(Brand.version)"
    }

    @ViewBuilder
    private var menu: some View {
        Button("Open \(Brand.name)") { model.openHammerControl() }
        Button("Run update") { model.runUpdate() }
            .disabled(model.running || model.loading)
        Button("Refresh") { model.refresh() }
            .disabled(model.loading)

        Divider()

        Button("Open logs") { model.openLogs() }
        Button("Copy diagnostics") { model.copyDiagnostics() }

        Divider()

        Button("Settings…") { route = .settings }
        Button("About \(Brand.name)") { route = .about }

        Divider()

        Button("Quit \(Brand.name)") { model.quit() }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    Text(item.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(tab == item ? Color.primary : Color.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(tab == item ? Brand.forge : Color.clear)
                                .frame(height: 2)
                        }
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .padding(.horizontal, 6)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .overview:
            OverviewView(model: model) { tab = .updates }
        case .updates:
            UpdatesView(model: model)
        case .activity:
            ActivityView(model: model)
        }
    }

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Button {
                    model.runUpdate()
                } label: {
                    if model.running {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Run update", systemImage: "arrow.down.circle")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Brand.forge)
                .controlSize(.small)
                .disabled(model.running || model.loading)

                Button {
                    model.openHammerControl()
                } label: {
                    Label("Dashboard", systemImage: "safari")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    model.openLogs()
                } label: {
                    Image(systemName: "doc.text")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Open logs")

                Spacer()
            }

            if let message = model.actionMessage {
                Text(message)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var footer: some View {
        HStack {
            Text(Brand.copyright)
                .font(.system(size: 8))
                .foregroundStyle(.tertiary)

            Spacer()

            Text("v\(Brand.version)")
                .font(.system(size: 8))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}
