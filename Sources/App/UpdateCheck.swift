//
//  UpdateCheck.swift
//  ScrollSwitch
//
//  Manual update check for Scroll Switch.
//
//  It runs ONLY when the user picks "Check for Updates…" in the secondary
//  menu: one plain HTTPS GET of a tiny version manifest on the project's own
//  website — no identifiers, no telemetry, and no automatic or periodic
//  checks. If the manifest lists a newer version, a dialog offers to open
//  the download page; otherwise a quiet banner confirms this copy is current.
//

import AppKit
import Foundation
import os

@MainActor
enum UpdateCheck {

    private static let log = Logger(subsystem: scrollSwitchLogSubsystem, category: "update")

    /// The tiny manifest uploaded next to the app's webpage. It is the only
    /// thing this check reads, and the only file the maintainer edits to
    /// announce a new release.
    static let manifestURL = URL(string: "https://hetkaptah.com/apps/scroll-switch/version.json")!

    /// Where the Download button goes when the manifest carries no download_url.
    static let fallbackDownloadURL = URL(string: "https://hetkaptah.com/apps/scroll-switch/")!

    /// The fields the manifest carries. `version` is required; the rest optional.
    struct Manifest {
        let version: String
        let downloadURL: URL?
        let notes: String

        static func parse(_ data: Data) -> Manifest? {
            guard
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let version = object["version"] as? String,
                !version.isEmpty
            else { return nil }
            let downloadURL = (object["download_url"] as? String).flatMap { URL(string: $0) }
            let notes = object["release_notes"] as? String ?? ""
            return Manifest(version: version, downloadURL: downloadURL, notes: notes)
        }
    }

    /// The version this copy was built from (CFBundleShortVersionString).
    static var installedVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// -1 installed is older, 0 equal, +1 installed is newer; nil when either
    /// string is malformed, so a broken manifest can never fake an upgrade.
    static func compare(_ installed: String, _ manifest: String) -> Int? {
        let numbers = { (text: String) -> [Int]? in
            let parts = text.split(separator: ".").map { Int($0) }
            guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
            return parts.map { $0! }
        }
        guard let left = numbers(installed), let right = numbers(manifest) else { return nil }
        for index in 0..<max(left.count, right.count) {
            let l = index < left.count ? left[index] : 0
            let r = index < right.count ? right[index] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        return 0
    }

    /// The menu action: fetch the manifest once and report the result honestly.
    static func checkManually(banner: Banner, anchor: NSView?) async {
        log.notice("Update check requested by the user.")
        do {
            let request = URLRequest(url: manifestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            guard let manifest = Manifest.parse(data) else {
                throw URLError(.cannotParseResponse)
            }
            switch compare(installedVersion, manifest.version) {
            case .none:
                log.error("Update check: malformed version strings (installed=\(installedVersion, privacy: .public), manifest=\(manifest.version, privacy: .public)).")
                banner.showMessage(
                    symbolName: "exclamationmark.circle.fill",
                    title: "Could not compare versions",
                    text: "The update information on the website is malformed. Please check hetkaptah.com later.",
                    anchor: anchor
                )
            case .some(let ordering) where ordering >= 0:
                log.notice("Update check: this copy (\(installedVersion, privacy: .public)) is up to date.")
                banner.showMessage(
                    symbolName: "checkmark.circle.fill",
                    title: "You are up to date",
                    text: "Scroll Switch \(installedVersion) is the latest version.",
                    anchor: anchor
                )
            case .some:
                log.notice("Update check: version \(manifest.version, privacy: .public) is available.")
                offerDownload(manifest)
            }
        } catch {
            log.error("Update check failed: \(error.localizedDescription, privacy: .public)")
            banner.showMessage(
                symbolName: "exclamationmark.circle.fill",
                title: "Could not check for updates",
                text: "The website could not be reached. Check your connection and try again later.",
                anchor: anchor
            )
        }
    }

    /// A newer version exists: show it, and open the download when asked.
    private static func offerDownload(_ manifest: Manifest) {
        let alert = NSAlert()
        alert.messageText = "Scroll Switch \(manifest.version) is available"
        var informative = "You are running version \(installedVersion)."
        if !manifest.notes.isEmpty {
            informative += "\n\nWhat's new:\n\(manifest.notes)"
        }
        alert.informativeText = informative
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(manifest.downloadURL ?? fallbackDownloadURL)
        }
    }
}
