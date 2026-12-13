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
        .help(model.isUpToDate ? "\(Brand.name) is up to date" : Brand.name)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
