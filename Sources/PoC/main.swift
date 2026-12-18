//
//  main.swift
//  scroll-poc — Stage 1 proof of concept and verification tool for Scroll Switch.
//
//  Compiled together with Sources/ScrollDirection.swift, so it reads and changes
//  the preference exactly like the menu bar app does:
//
//      swiftc -O Sources/ScrollDirection.swift Sources/PoC/main.swift -o scroll-poc
//
//      scroll-poc status           read the preference
//      scroll-poc on | off | toggle  set it (no change to anything else)
//      scroll-poc reapply           write the current mode again (no change) to learn
//                                  whether the private function is available
//      scroll-poc loop N            toggle N times, verifying after every step, and
//                                  restore the starting mode
//
//  Exit codes for set commands: 0 verified + applied by the private function,
//  10 verified but instant switching unavailable, 20 written but not verified, 30 failed.
//

import Foundation

let exitCodes: (verifiedAndApplied: Int32, verifiedWithoutInstantApply: Int32, notVerified: Int32, failed: Int32) = (0, 10, 20, 30)

func mode(of outcome: ToggleOutcome) -> ScrollMode { (try? ScrollDirection.currentMode()) ?? outcome.target }

func printStored() -> Bool {
    do {
        let stored = try ScrollDirection.storedNaturalScrolling()
        let current = try ScrollDirection.currentMode()
        print("mode=\(current.id) natural_scrolling=\(stored.map { $0 ? "on" : "off" } ?? "unset")")
        return true
    } catch {
        print("ERROR could not read the preference: \(error)")
        return false
    }
}

/// Prints the result in `key=value` lines so that Scripts/verify-macos.sh can parse them.
func report(_ outcome: ToggleOutcome) {
    let stored = (try? ScrollDirection.storedNaturalScrolling()).map { $0 ? 1 : 0 } ?? -1
    print("result=\(outcome.target.id)")
    print("preference_verified=\(outcome.preferenceVerified ? "yes" : "no")")
    print("instant_apply=\(outcome.liveApply.appliedImmediately ? "yes" : "no")")
    print("apply_detail=\(outcome.liveApply.summary)")
    print("defaults=\(stored)")
}

var status: Int32 = 0
let arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.first ?? "status"
let parameter = arguments.count > 1 ? arguments[1] : ""

switch command {
case "status":
    status = printStored() ? 0 : exitCodes.failed

case "on", "off", "toggle":
    let outcome = command == "on"
        ? ScrollDirection.set(.trackpad)
        : command == "off"
            ? ScrollDirection.set(.mouse)
            : ScrollDirection.toggle()
    report(outcome)
    switch outcome.outcomeKind {
    case .switched: status = exitCodes.verifiedAndApplied
    case .savedWithoutInstantApply: status = exitCodes.verifiedWithoutInstantApply
    case .failed: status = outcome.liveApply == .notAttempted ? exitCodes.failed : exitCodes.notVerified
    }

case "reapply":
    report(ScrollDirection.reapply())

case "loop":
    let count = max(1, Int(parameter) ?? 20)
    let start = try? ScrollDirection.currentMode()
    var failures = 0
    for step in 1...count {
        let outcome = ScrollDirection.toggle()
        let stored = (try? ScrollDirection.storedNaturalScrolling()).map { $0 ? 1 : 0 } ?? -1
        let ok = outcome.preferenceVerified && outcome.liveApply.appliedImmediately
        if !ok { failures += 1 }
        print("step=\(step) mode=\(mode(of: outcome).id) defaults=\(stored) verified=\(outcome.preferenceVerified ? "yes" : "no") instant_apply=\(outcome.liveApply.appliedImmediately ? "yes" : "no")")
        Thread.sleep(forTimeInterval: 0.4)
    }
    if let start { ScrollDirection.set(start) }
    print("loop_failures=\(failures) of \(count)")
    status = failures == 0 ? 0 : exitCodes.notVerified

default:
    print("""
    Unknown command "\(command)".
    Usage: scroll-poc status | on | off | toggle | reapply | loop [N]
    """)
    status = 64
}

exit(status)
