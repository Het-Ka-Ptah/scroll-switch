//
//  Banner.swift
//  ScrollSwitch
//
//  A small native HUD panel under the menu bar icon that confirms the new mode.
//
//  It is a plain AppKit panel, not a Notification Center banner. Notification
//  Center would require the user to allow notifications for this app in System
//  Settings; the panel needs no permission and shows exactly what was verified.
//

import AppKit
import os

@MainActor
final class Banner {

    private let panel: NSPanel
    private let iconView = NSImageView(frame: .zero)
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(wrappingLabelWithString: "")
    private var hideTask: Task<Void, Never>?

    private static let size = NSSize(width: 330, height: 74)

    init() {
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.nonactivatingPanel, .hudWindow],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.transient, .fullScreenAuxiliary]
        panel.appearance = NSAppearance(named: .darkAqua)

        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: Self.size))
        effect.material = .hudWindow
        effect.state = .active
        effect.blendingMode = .behindWindow
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 14
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        panel.contentView = effect

        iconView.imageScaling = .scaleProportionallyDown
        titleLabel.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        detailLabel.font = NSFont.systemFont(ofSize: 12)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.maximumNumberOfLines = 2
        effect.addSubview(iconView)
        effect.addSubview(titleLabel)
        effect.addSubview(detailLabel)
    }

    /// Confirms one set / toggle with wording that claims only what was verified.
    func show(outcome: ToggleOutcome, anchor: NSView?) {
        let symbolName: String
        let title: String
        let detail: String
        var seconds = 1.8
        switch outcome.outcomeKind {
        case .switched:
            symbolName = outcome.target == .mouse ? "computermouse.fill" : "hand.tap.fill"
            title = outcome.target.title
            detail = outcome.target.detail
        case .savedWithoutInstantApply:
            symbolName = "exclamationmark.circle.fill"
            title = "\(outcome.target.title) saved"
            detail = "Instant switching is unavailable here. Log out and back in to apply."
            seconds = 4        // more to read than a plain confirmation
        case .failed:
            symbolName = "xmark.octagon.fill"
            title = "Could not switch scrolling"
            detail = "The setting was not changed. Open Console and search for app.scrollswitch.mac."
            seconds = 4
        }
        showMessage(symbolName: symbolName, title: title, detail: detail, anchor: anchor, seconds: seconds)
    }

    func showMessage(symbolName: String, title: String, text: String, anchor: NSView?) {
        showMessage(symbolName: symbolName, title: title, detail: text, anchor: anchor, seconds: 2.6)
    }
    private func showMessage(symbolName: String, title: String, detail: String, anchor: NSView?, seconds: Double) {
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 24, weight: .medium))
        titleLabel.stringValue = title
        detailLabel.stringValue = detail

        let height = Self.size.height
        iconView.frame = NSRect(x: 14, y: (height - 30) / 2, width: 30, height: 30)
        titleLabel.frame = NSRect(x: 56, y: height - 13 - 19, width: 260, height: 19)
        detailLabel.frame = NSRect(x: 56, y: 10, width: 260, height: height - 13 - 19 - 10)

        position(relativeTo: anchor)

        hideTask?.cancel()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        } else {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            panel.animator().alphaValue = 1
        }
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    /// Centers the panel horizontally under the menu bar icon, on the screen showing that icon.
    private func position(relativeTo anchor: NSView?) {
        guard let anchor, let window = anchor.window else {
            if let screen = NSScreen.main {
                let visible = screen.visibleFrame
                panel.setFrameOrigin(NSPoint(x: visible.midX - panel.frame.width / 2, y: visible.maxY - panel.frame.height - 10))
            }
            return
        }
        let anchorOnScreen = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        var origin = NSPoint(
            x: anchorOnScreen.midX - panel.frame.width / 2,
            y: anchorOnScreen.minY - panel.frame.height - 8
        )
        let anchorPoint = NSPoint(x: anchorOnScreen.midX, y: anchorOnScreen.midY)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(anchorPoint) }) {
            let visible = screen.visibleFrame
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - panel.frame.width - 8)
        }
        panel.setFrameOrigin(origin)
    }

    private func dismiss() {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup(
            { context in
                context.duration = 0.2
                panel.animator().alphaValue = 0
            },
            completionHandler: { [weak self] in self?.panel.orderOut(nil) }
        )
    }
}
