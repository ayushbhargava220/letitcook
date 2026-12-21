import AppKit
import SwiftUI

@main
struct LetItCookApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(appDelegate.cook)
                .environmentObject(appDelegate.cook.helper)
        } label: {
            MenuBarIcon(cook: appDelegate.cook)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(appDelegate.cook.helper)
        }
    }
}

/// Menu bar icon: a laptop normally, a flame while we're holding the Mac awake.
private struct MenuBarIcon: View {
    @ObservedObject var cook: CookController
    var body: some View {
        Image(systemName: cook.holding ? "flame.fill" : "laptopcomputer")
            .accessibilityLabel(cook.holding ? "letitcook: keeping Mac awake" : "letitcook")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let cook: CookController

    override init() {
        cook = CookController()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        cook.start()
        UpdateChecker.shared.start()
        OnboardingWindow.showIfNeeded(helper: cook.helper)
    }

    /// Never quit while sleep is disabled: release first, then let the app exit.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await cook.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
