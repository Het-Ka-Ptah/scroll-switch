//
//  StatusBarController.swift
//  ScrollSwitch
//
//  The menu bar icon: LEFT CLICK toggles scrolling right away. A right click
//  (or Control / Option click) opens the small secondary menu.
//

import AppKit
import os

@MainActor
final class StatusBarController {

    private let statusItem: NSStatusItem
    private let banner = Banner()
    private let log = Logger(subsystem: scrollSwitchLogSubsystem, category: "menu")

    init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "ScrollSwitch.StatusItem"   // keeps the icon position across launches
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)
        _ = statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        // System Settings posts this when the user flips "Natural scrolling" there instead.
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(scrollDirectionDidChange),
            name: swipeScrollDirectionDidChangeNotification,
            object: nil
        )

        refresh()
    }

    // MARK: Click handling

    @objc
    private func statusItemClicked() {
        guard let event = NSApp.currentEvent else {
            toggle()
            return
        }
        let wantsMenu = event.type == .rightMouseUp
            || (event.type == .leftMouseUp
                && (event.modifierFlags.contains(.control) || event.modifierFlags.contains(.option)))
        if wantsMenu {
            showMenu()
        } else {
            // A left click without Control/Option actually reached the toggle handler.
            // This is the event Scripts/verify-macos.sh --watch counts in its click test.
            log.notice("TOGGLE_REQUESTED: left click on the menu bar icon.\(verificationRunSuffix, privacy: .public)")
            toggle()
        }
    }

    private func toggle() {
        let outcome = ScrollDirection.toggle()
        refresh()
        banner.show(outcome: outcome, anchor: statusItem.button)
    }

    // MARK: Icon

    /// Distributed notifications arrive on the main thread through the run loop.
    @objc
    private func scrollDirectionDidChange(_ notification: Notification) {
        refresh()
    }

    /// Re-reads the real state and updates icon and tool tip.
    func refresh() {
        guard let button = statusItem.button else { return }
        do {
            let mode = try ScrollDirection.currentMode()
            button.image = Self.menuBarImage(for: mode)
            button.title = button.image == nil ? (mode == .mouse ? "M" : "T") : ""
            button.toolTip = "Scroll Switch — \(mode.title) (\(mode.detail)). Click to switch. Right-click for options."
        } catch {
            button.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            button.title = button.image == nil ? "!" : ""
            button.toolTip = "Scroll Switch — could not read the current setting: \(error.localizedDescription)"
        }
    }

    /// Mouse and trackpad symbols drawn as template images so they follow the menu bar's appearance.
    private static func menuBarImage(for mode: ScrollMode) -> NSImage? {
        let names = mode == .mouse ? ["computermouse.fill", "computermouse"] : ["hand.tap.fill", "hand.tap"]
        for name in names {
            guard let image = NSImage(systemSymbolName: name, accessibilityDescription: mode.title) else { continue }
            image.isTemplate = true
            return image
        }
        return nil
    }

    // MARK: Secondary menu

    @objc
    private func showMenu() {
        let menu = makeMenu()
        // Keep the icon highlighted while the menu is open, as menu bar menus do.
        statusItem.button?.highlight(true)
        // The menu's top left corner: the bottom left corner of the icon, so it opens just under the menu bar.
        _ = menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: statusItem.button)
        statusItem.button?.highlight(false)
        refresh()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu(title: "Scroll Switch")

        let mode = (try? ScrollDirection.currentMode()) ?? .trackpad
        menu.addItem(disabledItem(title: "Scroll Switch"))
        menu.addItem(disabledItem(title: "\(mode.title) — \(mode.detail)"))
        menu.addItem(.separator())
        menu.addItem(item(title: "Switch to \(mode.other.title)", action: #selector(toggleFromMenu)))
        menu.addItem(.separator())
        menu.addItem(item(title: "Check for Updates…", action: #selector(checkForUpdates)))
        menu.addItem(.separator())

        let launchItem = item(title: "Launch at Login", action: #selector(toggleLaunchAtLogin))
        launchItem.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(launchItem)
        if LaunchAtLogin.needsApproval {
            menu.addItem(item(title: "Review in Login Items Settings…", action: #selector(openLoginItemsSettings)))
        }
        menu.addItem(.separator())
        menu.addItem(item(title: "About Scroll Switch", action: #selector(showAbout)))
        menu.addItem(item(title: "Scroll Switch Website", action: #selector(openWebsite)))
        menu.addItem(item(title: "Source Code on GitHub", action: #selector(openGitHub)))
        menu.addItem(item(title: "Support Scroll Switch…", action: #selector(openSupport)))
        menu.addItem(.separator())
        menu.addItem(item(title: "Quit Scroll Switch", action: #selector(quit), keyEquivalent: "q"))
        return menu
    }

    private static let websiteURL = URL(string: "https://hetkaptah.com/apps/scroll-switch/")!
    private static let githubURL = URL(string: "https://github.com/Het-Ka-Ptah/scroll-switch")!
    private static let supportURL = URL(string: "https://hetkaptah.com/apps/scroll-switch/support/")!

    private func aboutCredits() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        let credits = NSMutableAttributedString(
            string: "Free and open-source macOS utility by HETKAPTAH.\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .paragraphStyle: paragraph
            ]
        )
        credits.append(NSAttributedString(
            string: "https://hetkaptah.com/apps/scroll-switch\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .link: Self.websiteURL,
                .paragraphStyle: paragraph
            ]
        ))
        credits.append(NSAttributedString(
            string: "https://github.com/Het-Ka-Ptah/scroll-switch\n\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .link: Self.githubURL,
                .paragraphStyle: paragraph
            ]
        ))
        credits.append(NSAttributedString(
            string: "Released under the GNU GPL v3 License.",
            attributes: [
                .font: NSFont.systemFont(ofSize: 10),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph
            ]
        ))
        return credits
    }

    private func item(title: String, action: Selector, keyEquivalent: String = "") -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        menuItem.target = self
        return menuItem
    }

    private func disabledItem(title: String) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menuItem.isEnabled = false
        menuItem.target = self
        return menuItem
    }

    @objc
    private func toggleFromMenu() {
        // Not a click on the icon; the verification script counts these separately.
        log.notice("MENU_TOGGLE: \"Switch to\" chosen in the menu.\(verificationRunSuffix, privacy: .public)")
        toggle()
    }

    @objc
    private func toggleLaunchAtLogin() {
        let outcome = LaunchAtLogin.set(enabled: !LaunchAtLogin.isEnabled)
        switch outcome {
        case .enabled:
            banner.showMessage(symbolName: "checkmark.circle.fill", title: "Launch at Login", text: "Scroll Switch will open whenever you log in.", anchor: statusItem.button)
        case .disabled:
            banner.showMessage(symbolName: "checkmark.circle.fill", title: "Launch at Login", text: "Off. Scroll Switch will not open when you log in.", anchor: statusItem.button)
        case .needsApproval:
            banner.showMessage(symbolName: "exclamationmark.circle.fill", title: "Almost done", text: "Turn Scroll Switch on under Login Items in System Settings.", anchor: statusItem.button)
        case .notInstalled(let path):
            log.error("Launch at Login refused: app is at \(path, privacy: .public), not in an Applications folder.")
            banner.showMessage(symbolName: "exclamationmark.circle.fill", title: "Move Scroll Switch first", text: "Put Scroll Switch in the Applications folder, then try again.", anchor: statusItem.button)
        case .failed(let reason):
            log.error("Launch at Login failed: \(reason, privacy: .public)")
            banner.showMessage(symbolName: "exclamationmark.circle.fill", title: "Could not change Launch at Login", text: "See Login Items in System Settings.", anchor: statusItem.button)
        }
    }

    @objc
    private func openLoginItemsSettings() {
        LaunchAtLogin.openSystemSettings()
    }

    @objc
    private func checkForUpdates() {
        Task { await UpdateCheck.checkManually(banner: banner, anchor: statusItem.button) }
    }

    @objc
    private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: aboutCredits()
        ])
    }

    @objc
    private func openWebsite() {
        NSWorkspace.shared.open(Self.websiteURL)
    }

    @objc
    private func openGitHub() {
        NSWorkspace.shared.open(Self.githubURL)
    }

    @objc
    private func openSupport() {
        NSWorkspace.shared.open(Self.supportURL)
    }

    @objc
    private func quit() {
        log.notice("Quit.")
        NSApp.terminate(nil)
    }
}
