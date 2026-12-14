import AppKit
import Combine
import SwiftUI

@main
struct HammerMenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = StatusModel.shared

    var body: some Scene {
        #if ENTERPRISE
            Window("Hammer Control", id: "enterprise") {
                EnterpriseWindowView(model: model)
            }
            .defaultSize(width: 1080, height: 720)
            .windowResizability(.contentMinSize)
        #endif
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = StatusModel.shared
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var menu: NSMenu!
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if ENTERPRISE
            NSApp.setActivationPolicy(.regular)
        #else
            NSApp.setActivationPolicy(.accessory)
        #endif

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.image = Brand.menuBarImage
            button.image?.isTemplate = true
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = Brand.displayName
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.contentSize = NSSize(width: Layout.width, height: 640)
        popover.contentViewController = NSHostingController(rootView: ContentView(model: model))

        buildMenu()
        observePendingCount()

        model.refresh()
        model.startAutoRefresh()
    }

    private func buildMenu() {
        let menu = NSMenu()

        #if ENTERPRISE
            let openAction = #selector(openHammerControl)
        #else
            let openAction = #selector(openPopover)
        #endif

        let open = NSMenuItem(
            title: "Open \(Brand.displayName)",
            action: openAction,
            keyEquivalent: ""
        )
        let settings = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        let status = NSMenuItem(
            title: "Check Status Now",
            action: #selector(checkStatusNow),
            keyEquivalent: ""
        )
        #if ENTERPRISE
            let downloadUpdate = NSMenuItem(
                title: "Download latest version…",
                action: #selector(downloadLatestEnterprise),
                keyEquivalent: ""
            )
        #else
            let updates = NSMenuItem(
                title: "Check for Updates…",
                action: #selector(checkForUpdates),
                keyEquivalent: ""
            )
        #endif
        let quit = NSMenuItem(
            title: "Quit \(Brand.displayName)",
            action: #selector(quit),
            keyEquivalent: "q"
        )

        menu.addItem(open)
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(status)

        #if ENTERPRISE
            menu.addItem(downloadUpdate)
        #else
            menu.addItem(updates)
        #endif

        #if !ENTERPRISE
            menu.addItem(.separator())

            let uninstall = NSMenuItem(
                title: "Uninstall \(Brand.displayName)…",
                action: #selector(confirmUninstall),
                keyEquivalent: ""
            )
            menu.addItem(uninstall)
        #endif

        menu.addItem(.separator())
        menu.addItem(quit)

        for item in menu.items {
            item.target = self
        }

        self.menu = menu
    }

    private func observePendingCount() {
        model.$status
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                guard let button = self?.statusItem.button else {
                    return
                }

                let pending = status?.pendingCount ?? 0
                button.title = pending > 0 ? " \(pending)" : ""
                button.imagePosition = pending > 0 ? .imageLeading : .imageOnly
            }
            .store(in: &cancellables)
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp
            || NSApp.currentEvent?.modifierFlags.contains(.control) == true
        {
            statusItem.menu = menu
            sender.performClick(nil)
            statusItem.menu = nil

            return
        }

        #if ENTERPRISE
            openEnterpriseWindow()
        #else
            togglePopover(sender)
        #endif
    }

    #if ENTERPRISE
        @objc private func openHammerControl() {
            openEnterpriseWindow()
        }

        private func openEnterpriseWindow() {
            NSApp.activate(ignoringOtherApps: true)

            if let window = NSApp.windows.first(where: { $0.title == "Hammer Control" }) {
                window.makeKeyAndOrderFront(nil)
            }
        }
    #endif

    private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }

        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showPopover() {
        guard let button = statusItem.button else {
            return
        }

        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }

        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openPopover() {
        showPopover()
    }

    @objc private func openSettings() {
        model.openSettingsOnNextShow = true

        #if ENTERPRISE
            openEnterpriseWindow()
        #else
            showPopover()
        #endif
    }

    #if ENTERPRISE
        @objc private func downloadLatestEnterprise() {
            model.downloadLatestEnterprise()
        }
    #endif

    @objc private func checkStatusNow() {
        model.showOverviewOnNextShow = true

        #if ENTERPRISE
            openEnterpriseWindow()
        #else
            showPopover()
        #endif

        model.refresh()
    }

    @objc private func checkForUpdates() {
        Task { await model.checkForUpdates() }
    }

    #if !ENTERPRISE
        @objc private func confirmUninstall() {
            let alert = NSAlert()
            alert.messageText = "Uninstall \(Brand.displayName)?"
            alert.informativeText =
                "This removes the app, the engine, the helper and local state from this Mac."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Uninstall")

            guard alert.runModal() == .alertSecondButtonReturn else {
                return
            }

            model.uninstall()
        }
    #endif

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
