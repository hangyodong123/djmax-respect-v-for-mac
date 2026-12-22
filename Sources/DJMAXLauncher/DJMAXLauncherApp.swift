import SwiftUI
import AppKit
import DJMAXCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        // Recover any stale audio/IME/process-priority state left behind if a previous session crashed
        _ = WatchdogGuard.recoverIfNeeded()
        BottleManager.restoreSteamWebHelperPriority()
        BottleManager.cleanupOrphanedWineDevices()
    }

    func applicationWillTerminate(_ notification: Notification) {
        _ = WatchdogGuard.recoverIfNeeded()
        BottleManager.restoreSteamWebHelperPriority()
        BottleManager.cleanupOrphanedWineDevices()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct DJMAXLauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("DJMAX Mac Launcher") {
            ContentView()
                .frame(minWidth: 860, minHeight: 680)
        }
        .windowResizability(.contentMinSize)
    }
}
