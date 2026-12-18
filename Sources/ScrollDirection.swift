//
//  ScrollDirection.swift
//  ScrollSwitch
//
//  Reads and changes Apple's global "Natural scrolling" preference
//  (com.apple.swipescrolldirection) for the current user.
//
//  This file has no UI dependencies. The menu bar app and the command line
//  proof of concept (Sources/PoC/main.swift) are compiled from this same file,
//  so what the proof of concept verifies is exactly what the app does.
//

import Foundation
import os

/// The preference key that System Settings > Mouse / Trackpad > "Natural scrolling" writes.
let scrollDirectionPreferenceKey = "com.apple.swipescrolldirection"

/// Distributed notification that Apple's Mouse and Trackpad panes post when the
/// "Natural scrolling" checkbox changes. Preference panes observe it to refresh their UI.
/// Posting it is public API (DistributedNotificationCenter); only the name is undocumented.
let swipeScrollDirectionDidChangeNotification = Notification.Name("SwipeScrollDirectionDidChangeNotification")

let scrollSwitchLogSubsystem = "app.scrollswitch.mac"

// MARK: - Log lines for the verification script

/// Set only when Scripts/verify-macos.sh opens the app with `--verify-run <id>`. The script
/// then picks this run's lines out of the unified log by that id instead of by time.
/// nil in normal use; it adds a suffix to a few log lines and changes nothing else.
let verificationRunID: String? = {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: "--verify-run"),
          arguments.indices.contains(index + 1) else { return nil }
    return arguments[index + 1]
}()

/// " run=<id>" while a verification run is open, otherwise an empty string.
var verificationRunSuffix: String { verificationRunID.map { " run=\($0)" } ?? "" }

/// Natural Scrolling ON = Trackpad mode, Natural Scrolling OFF = Mouse mode.
enum ScrollMode: Equatable {
    case trackpad
    case mouse

    init(naturalScrollingEnabled: Bool) {
        self = naturalScrollingEnabled ? .trackpad : .mouse
    }

    var naturalScrollingEnabled: Bool { self == .trackpad }

    var other: ScrollMode { self == .trackpad ? .mouse : .trackpad }

    var title: String { self == .trackpad ? "Trackpad Mode" : "Mouse Mode" }

    var detail: String { self == .trackpad ? "Natural Scrolling On" : "Natural Scrolling Off" }

    /// Stable machine readable name used by the proof of concept and the verification script.
    var id: String { self == .trackpad ? "trackpad" : "mouse" }
}

enum ScrollDirectionError: Error, CustomStringConvertible {
    case preferenceCouldNotBeRead
    case preferenceCouldNotBeSaved

    var description: String {
        switch self {
        case .preferenceCouldNotBeRead: return "The scrolling preference could not be read."
        case .preferenceCouldNotBeSaved: return "The scrolling preference could not be saved."
        }
    }
}

/// What Apple's private framework did when asked to make running apps follow the new direction.
enum LiveApplyResult: Equatable {
    /// The function was found and returned. (Whether running apps really changed direction is
    /// not observable by the app; see the compatibility report.)
    case appliedByPrivateFunction
    /// PreferencePanesSupport.framework could not be loaded on this macOS version.
    case frameworkUnavailable(reason: String)
    /// The framework loaded but exports neither known spelling of the function.
    case functionMissing(reason: String)
    /// The preference was never written, so no live apply was attempted.
    case notAttempted

    /// True only when the private function was actually called.
    var appliedImmediately: Bool { self == .appliedByPrivateFunction }

    /// One line for logs and the verification script.
    var summary: String {
        switch self {
        case .appliedByPrivateFunction:
            return "applied by PreferencePanesSupport setSwipeScrollDirection"
        case .frameworkUnavailable(let reason):
            return "PreferencePanesSupport.framework unavailable: \(reason)"
        case .functionMissing(let reason):
            return "setSwipeScrollDirection missing in the framework: \(reason)"
        case .notAttempted:
            return "not attempted"
        }
    }
}

/// The result of one set / toggle, reported honestly.
struct ToggleOutcome {
    /// The mode read from the system right before the change; nil when it could not be read.
    let previous: ScrollMode?
    /// The mode the user asked for.
    let target: ScrollMode
    /// True only if the preference was read back from the system and equals the target.
    let preferenceVerified: Bool
    let liveApply: LiveApplyResult

    /// What may honestly be claimed after this action.
    var outcomeKind: OutcomeKind {
        if !preferenceVerified { return .failed }
        return liveApply.appliedImmediately ? .switched : .savedWithoutInstantApply
    }

    enum OutcomeKind { case switched, savedWithoutInstantApply, failed }
}

// MARK: - Preference access (public API only)

enum ScrollDirection {

    private static let log = Logger(subsystem: scrollSwitchLogSubsystem, category: "toggle")

    /// The real current state, read from the system on every call; nothing is cached.
    /// A Mac that has never had the preference set is treated as Natural Scrolling on
    /// (Apple's default); the first switch then writes an explicit value.
    static func currentMode() throws -> ScrollMode {
        ScrollMode(naturalScrollingEnabled: try readNaturalScrolling() ?? true)
    }

    // MARK: Which store

    /// The store macOS keeps this key in: the current user's global domain, the same one for
    /// every Mac the user signs in to. CFPreferences parameters are ordered
    /// (applicationID, userName, hostName), and the hostName decides which FILE is used:
    ///
    /// - `kCFPreferencesAnyHost`    -> ~/Library/Preferences/.GlobalPreferences.plist
    /// - `kCFPreferencesCurrentHost` -> ~/Library/Preferences/ByHost/.GlobalPreferences.<UUID>.plist
    ///
    /// (CoreFoundation source, `_CFPreferencesURLForStandardDomainWithSafetyLevel`.)
    /// System Settings and `defaults read -g` use the first file; when a sandboxed program
    /// tries to change the setting there, macOS refuses with
    /// "Domain: kCFPreferencesAnyApplication, User: kCFPreferencesCurrentUser, ByHost: No".
    /// A value written to the second file is invisible to `defaults read -g` and can shadow the
    /// real value for programs that read through the full search list, so it is never used here.
    /// Apple's page for `kCFPreferencesAnyHost` says only "This option is not supported"; in
    /// practice it is the option CoreFoundation's own application preferences and Apple's
    /// `defaults` tool use for the current user, and Scripts/verify-macos.sh checks on every
    /// Mac that a write here is what `defaults read -g` reads back.
    private static let applicationID = kCFPreferencesAnyApplication
    private static let userName = kCFPreferencesCurrentUser
    private static let hostName = kCFPreferencesAnyHost

    /// Reads the stored preference. Returns nil when the preference does not exist yet.
    private static func readNaturalScrolling() throws -> Bool? {
        guard CFPreferencesSynchronize(applicationID, userName, hostName) else {
            throw ScrollDirectionError.preferenceCouldNotBeRead
        }
        guard let value = CFPreferencesCopyValue(scrollDirectionPreferenceKey as CFString, applicationID, userName, hostName) else {
            return nil
        }
        if let number = value as? NSNumber { return number.boolValue }
        throw ScrollDirectionError.preferenceCouldNotBeRead
    }

    /// The stored value for callers outside the app (the proof of concept): 1, 0 or nil.
    static func storedNaturalScrolling() throws -> Bool? {
        try readNaturalScrolling()
    }

    /// Persists the value in the current user's global preferences domain, which is where
    /// macOS itself stores this key. This is the same write as
    /// `defaults write -g com.apple.swipescrolldirection -bool <value>`, without starting a process.
    private static func persist(naturalScrollingEnabled: Bool) throws {
        CFPreferencesSetValue(
            scrollDirectionPreferenceKey as CFString,
            naturalScrollingEnabled ? kCFBooleanTrue : kCFBooleanFalse,
            applicationID,
            userName,
            hostName
        )
        guard CFPreferencesSynchronize(applicationID, userName, hostName) else {
            throw ScrollDirectionError.preferenceCouldNotBeSaved
        }
    }

    /// Reads the preference back from the system and compares it with the target.
    private static func isStored(_ naturalScrollingEnabled: Bool) -> Bool {
        (try? readNaturalScrolling()) == naturalScrollingEnabled
    }

    /// Makes `target` the current mode: write, apply live through Apple's private function,
    /// verify by reading back, and tell listeners that the preference changed.
    @discardableResult
    static func set(_ target: ScrollMode) -> ToggleOutcome {
        let natural = target.naturalScrollingEnabled
        let previous = try? currentMode()
        log.notice("Requesting \(target.id, privacy: .public) (natural scrolling \(natural ? "on" : "off", privacy: .public)).")

        do {
            try persist(naturalScrollingEnabled: natural)
        } catch {
            log.error("Could not save the preference: \(error.localizedDescription, privacy: .public)\(verificationRunSuffix, privacy: .public)")
            return ToggleOutcome(previous: previous, target: target, preferenceVerified: false, liveApply: .notAttempted)
        }

        let liveApply = PreferencePanesSupport.setSwipeScrollDirection(naturalScrollingEnabled: natural)

        var verified = isStored(natural)
        if !verified {
            // The private function may have rewritten something else: write ours again and re-check.
            try? persist(naturalScrollingEnabled: natural)
            verified = isStored(natural)
        }

        // Refreshes System Settings panes and this app's own icon. Posting this is not a
        // substitute for the private function: see the compatibility report.
        DistributedNotificationCenter.default().postNotificationName(
            swipeScrollDirectionDidChangeNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )

        if verified {
            log.notice("\(target.id, privacy: .public): preference verified by read-back; live apply \(liveApply.summary, privacy: .public).\(verificationRunSuffix, privacy: .public)")
        } else {
            log.error("\(target.id, privacy: .public): preference was NOT verified by read-back; live apply \(liveApply.summary, privacy: .public).\(verificationRunSuffix, privacy: .public)")
        }
        return ToggleOutcome(previous: previous, target: target, preferenceVerified: verified, liveApply: liveApply)
    }

    /// Reads the actual current state and switches to the opposite mode.
    @discardableResult
    static func toggle() -> ToggleOutcome {
        guard let current = try? currentMode() else {
            log.error("Could not read the current preference; nothing was changed.\(verificationRunSuffix, privacy: .public)")
            return ToggleOutcome(previous: nil, target: .mouse, preferenceVerified: false, liveApply: .notAttempted)
        }
        return set(current.other)
    }

    /// Re-applies the current mode without changing it (used by the proof of concept's `reapply`).
    @discardableResult
    static func reapply() -> ToggleOutcome {
        guard let current = try? currentMode() else {
            log.error("Could not read the current preference; nothing was changed.\(verificationRunSuffix, privacy: .public)")
            return ToggleOutcome(previous: nil, target: .mouse, preferenceVerified: false, liveApply: .notAttempted)
        }
        return set(current)
    }
}

// MARK: - Private API, isolated

/// Every use of a private framework in Scroll Switch is in the single function below.
///
/// Apple's Mouse and Trackpad settings write `com.apple.swipescrolldirection` and then call
/// `setSwipeScrollDirection` from PreferencePanesSupport. Writing the preference alone does not
/// make running apps change direction; this call is what applies it without logging out.
/// It is undocumented, so it is loaded at run time and may be missing on any macOS version.
enum PreferencePanesSupport {

    private static let frameworkPath = "/System/Library/PrivateFrameworks/PreferencePanesSupport.framework/PreferencePanesSupport"

    /// The known spellings of the function; the first one that exists is used.
    private static let functionNames = ["setSwipeScrollDirection", "_setSwipeScrollDirection"]

    private static let log = Logger(subsystem: scrollSwitchLogSubsystem, category: "private-api")

    /// The only code in Scroll Switch that touches a private framework.
    ///
    /// - Returns: `.appliedByPrivateFunction` only if the framework loaded, the function was
    ///   found and the call returned; otherwise the reason it is unavailable. Nothing else is claimed.
    static func setSwipeScrollDirection(naturalScrollingEnabled: Bool) -> LiveApplyResult {
        guard let handle = dlopen(frameworkPath, RTLD_LAZY) else {
            let reason = dlerror().map { String(cString: $0) } ?? "unknown dlopen error"
            log.error("Private framework unavailable: \(reason, privacy: .public)")
            return .frameworkUnavailable(reason: reason)
        }
        // The handle stays open for the life of the process. System frameworks live in the
        // dyld shared cache and are never unloaded, so closing it would gain nothing.
        for name in functionNames {
            guard let symbol = dlsym(handle, name) else { continue }
            typealias SetSwipeScrollDirection = @convention(c) (Bool) -> Void
            let function = unsafeBitCast(symbol, to: SetSwipeScrollDirection.self)
            log.notice("Calling PreferencePanesSupport \(name, privacy: .public)(natural: \(naturalScrollingEnabled ? "true" : "false", privacy: .public)).")
            function(naturalScrollingEnabled)
            return .appliedByPrivateFunction
        }
        let reason = dlerror().map { String(cString: $0) } ?? "symbol not found"
        log.error("setSwipeScrollDirection is not exported on this macOS: \(reason, privacy: .public)")
        return .functionMissing(reason: reason)
    }
}
