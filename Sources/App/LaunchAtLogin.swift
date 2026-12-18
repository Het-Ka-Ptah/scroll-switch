//
//  LaunchAtLogin.swift
//  ScrollSwitch
//
//  Optional and OFF until the user turns it on in the secondary menu.
//  Uses the public ServiceManagement API (macOS 13 and later): no helper
//  program, no LaunchAgent file and nothing is registered behind the user's back.
//

import ServiceManagement

enum LaunchAtLogin {

    enum Outcome {
        case enabled
        case disabled
        /// Registered, but macOS wants the user to allow it under Login Items first.
        case needsApproval
        /// The app does not run from /Applications or ~/Applications, so a login item would break.
        case notInstalled(path: String)
        case failed(reason: String)
    }

    /// Read live every time: the user can also turn it off in System Settings.
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(enabled: Bool) -> Outcome {
        do {
            if !enabled {
                try SMAppService.mainApp.unregister()
                return .disabled
            }
            guard isInstalledInApplicationsFolder() else {
                return .notInstalled(path: Bundle.main.bundlePath)
            }
            try SMAppService.mainApp.register()
            return SMAppService.mainApp.status == .enabled ? .enabled : .needsApproval
        } catch {
            return .failed(reason: error.localizedDescription)
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// A login item must point at a stable place, otherwise it breaks on the next rebuild.
    private static func isInstalledInApplicationsFolder() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/Applications", home + "/Applications"].contains { Bundle.main.bundlePath.hasPrefix($0 + "/") }
    }
}
