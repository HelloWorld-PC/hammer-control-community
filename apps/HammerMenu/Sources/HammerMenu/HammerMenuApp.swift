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

        #if ENTERPRISE
            Window("Hammer Control Enterprise", id: "enterprise") {
                EnterpriseWindowView(model: model)
            }
            .defaultSize(width: 1080, height: 720)
            .windowResizability(.contentMinSize)
        #endif
    }
}

struct MenuBarLabel: View {
    @ObservedObject var model: StatusModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var pending: Int {
        model.status?.pendingCount ?? 0
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: Brand.menuBarImage)

            if pending > 0 {
                Text("\(pending)")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else if model.running {
                Circle()
                    .fill(Brand.forge)
                    .frame(width: 5, height: 5)
            } else if model.error != nil {
                Circle()
                    .fill(Color.red)
                    .frame(width: 5, height: 5)
            }
        }
        .animation(reduceMotion ? nil : Motion.badge, value: pending)
        .help(model.isUpToDate ? "\(Brand.displayName) is up to date" : Brand.displayName)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if ENTERPRISE
            NSApp.setActivationPolicy(.regular)
        #else
            NSApp.setActivationPolicy(.accessory)
        #endif
    }
}
