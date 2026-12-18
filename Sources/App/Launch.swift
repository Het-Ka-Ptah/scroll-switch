//
//  Launch.swift
//  ScrollSwitch
//
//  Entry point of the menu bar app. There is no storyboard and no window: the
//  app is an "accessory", so it never appears in the Dock or the App Switcher.
//

import AppKit
import ServiceManagement

@main
enum ScrollSwitch {
    @MainActor
    static func main() {
        // Maintenance command used by Scripts/uninstall.sh. It is the only way to take
        // the app out of Login Items cleanly once it is deleted; macOS would otherwise
        // keep a "not found" entry there. It changes nothing else and shows no icon.
        if CommandLine.arguments.contains("--unregister-login-item") {
            do {
                try SMAppService.mainApp.unregister()
            } catch {
                print("Launch at Login could not be turned off: \(error.localizedDescription)")
            }
            return
        }

        let application = NSApplication.shared
        let delegate = AppDelegate()
        // `NSApplication.delegate` is a weak reference. Without a storyboard nothing else keeps
        // the delegate alive, so this strong local variable must live for the whole run loop.
        application.delegate = delegate
        _ = application.setActivationPolicy(.accessory)
        application.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = StatusBarController()
    }
}
