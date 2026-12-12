import AppKit
import SwiftUI

@main
struct HammerMenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = StatusModel()

    var body: some Scene {
        MenuBarExtra {
            ContentView(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(nsImage: Brand.menuBarImage)

            if model.running || (model.status?.pendingCount ?? 0) > 0 {
                Circle()
                    .fill(Brand.forge)
                    .frame(width: 5, height: 5)
                    .offset(x: 2, y: -1)
            } else if model.error != nil {
                Circle()
                    .fill(Color.red)
                    .frame(width: 5, height: 5)
                    .offset(x: 2, y: -1)
            }
        }
        .help(model.isUpToDate ? "\(Brand.name) is up to date" : Brand.name)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
