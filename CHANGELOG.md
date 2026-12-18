# Scroll Switch — changes

## 1.2.0 (revision 5, 18 December 2026)

### Added

- **Check for Updates…** in the secondary menu (`Sources/App/UpdateCheck.swift`).
  It fetches one small manifest, `version.json`, from the app's webpage
  (`https://hetkaptah.com/apps/scroll-switch/version.json`) and compares it
  with the installed version. The check runs only when the user asks for it:
  no background or periodic connections, and nothing is ever sent to the
  website. A newer version opens a dialog with the release notes and a
  Download button; an up-to-date copy answers with a quiet banner. A
  malformed manifest can never fake an upgrade (version comparison returns
  nil on malformed input and is reported as an error).
- **About Scroll Switch** panel with HETKAPTAH credits, the app webpage and
  GitHub repository as clickable links, and the GNU GPL v3 license note.
- Menu items linking to the app's webpage
  (`https://hetkaptah.com/apps/scroll-switch/`) and the source repository
  (`https://github.com/Het-Ka-Ptah/scroll-switch`).
- **Support Scroll Switch…** menu item opening the project's support page
  (`https://hetkaptah.com/apps/scroll-switch/support/`). The page template
  (`site/apps/scroll-switch/support.html`) keeps the donation links on the
  maintainer's own site, so platforms can change without rebuilding the app.
- `LICENSE` (GNU GPL v3) and `NSHumanReadableCopyright` in `Info.plist`.
- `site/apps/scroll-switch/version.json`: the manifest to upload to the
  website together with the future app page (see `site/README.md`).

### Changed

- License switched from MIT to **GNU GPL v3** before the first public
  release: the maintainer wants every fork and modified distribution to stay
  free and open source under the same license (optional donations remain
  welcome and are linked from the app's menu).
- `Scripts/build.sh` now builds a **Universal binary** (arm64 + x86_64), so
  the same app runs on Apple Silicon and Intel Macs. It also writes a
  versioned disk image (`ScrollSwitch-<version>-universal.dmg`) plus a
  `SHA256SUMS.txt` checksum file, and strips extended attributes before
  signing: iCloud-synced folders such as `~/Documents` add attributes that
  make `codesign` fail with "resource fork, Finder information, or similar
  detritus not allowed".
- README rewritten for the public release (download links, first-open
  Gatekeeper steps, privacy of the manual update check).
- The old "Visit hetkaptah.com" menu item now opens the app's own page.

## 1.1.0 (revision 4, 17 December 2026)

Built on revision 3. `PATCH.diff` next to this file is the unified diff from
revision 3 to this revision.

### Defects fixed

1. **The setting was saved to a different file than System Settings uses**
   (`Sources/ScrollDirection.swift`).

   Revision 3 wrote `com.apple.swipescrolldirection` with `kCFPreferencesCurrentHost`.
   CoreFoundation maps that to `~/Library/Preferences/ByHost/.GlobalPreferences.<UUID>.plist`.
   System Settings and `defaults read -g` use `~/Library/Preferences/.GlobalPreferences.plist`,
   which is written with `kCFPreferencesAnyHost`. With revision 3 the app could report
   "verified" while `defaults read -g` still showed the old value and the scroll direction
   did not change.

   Revision 3 made the change because Apple's page for `kCFPreferencesAnyHost` says
   "This option is not supported". The evidence for the other option:

   - CoreFoundation's own source (`CFPreferences.c`, function
     `_CFPreferencesURLForStandardDomainWithSafetyLevel`): `kCFPreferencesAnyHost` gives
     `Library/Preferences/<domain>.plist`, `kCFPreferencesCurrentHost` gives
     `Library/Preferences/ByHost/<domain>.<host id>.plist`. Nothing in the source rejects
     `kCFPreferencesAnyHost` together with `kCFPreferencesCurrentUser`.
   - A reverse engineering of the Mouse settings pane (Shadowfacts, 2021) shows the
     preference being written to "Domain: kCFPreferencesAnyApplication,
     User: kCFPreferencesCurrentUser, ByHost: No".
   - The open source menu bar app "Natural" changes the setting with
     `defaults write -g com.apple.swipescrolldirection` plus `setSwipeScrollDirection`
     and reports "macOS 26 (Tahoe): Tested, works".

   The app now uses `kCFPreferencesAnyHost`. `Scripts/verify-macos.sh` reads both stores
   before and after the click test and reports it as a problem if the per-Mac copy changes.

2. **The click test of `Scripts/verify-macos.sh` could not work as written.**

   - `log show --start` was given a time in the form `2026-12-17T10:30:00Z`. The `log` man
     page lists only "YYYY-MM-DD", "YYYY-MM-DD HH:MM:SS" and "YYYY-MM-DD HH:MM:SSZZZZZ".
     The script now uses `--last <minutes>` and counts only log lines that carry the id of
     the current run (the app is opened with `--verify-run <id>` and writes ` run=<id>`).
   - `grep -c … || say 0` printed `0` twice when nothing matched, so the result
     "NO_PREF_CHANGE" could never be reached (it was reported as "MISMATCH").
   - Preference changes seen by a list that polls every half second were compared with the
     number of clicks, so two quick clicks produced a false "MISMATCH". The pass rule is now:
     the setting after the test equals the setting before it flipped once per click and per
     switch from the menu, the app read every switch back, and the live list showed at least
     one change. The list is kept for the eye.
   - `--watch` without a built app printed "Automatic checks passed." and exited with 0.
     It now reports the click test as not run and exits with 1.
   - The exit statuses 64 and 65 were described in the revision 3 notes but never returned;
     every failure ended with 1. They are now implemented, together with 66.
   - A copy of the app that was already open received the clicks instead of the build under
     test. The script now quits it for the time of the test and opens it again afterwards.
   - The script waited only once for the unified log, which writes new lines with a short
     delay. It now looks up to three times.

3. **Entitlements check of `Scripts/build.sh`.** `codesign -d --entitlements -` also
   prints its other display output, so the check could report entitlements that the app
   does not have. The script now asks for XML (`--xml`) and counts a `<key>` as an
   entitlement; an app with entitlements is reported as incomplete.

4. Small corrections: `cd` to the project folder stops the script when it fails; two
   unused variables were removed from `verify-macos.sh`; `Info.plist` is version 1.1.0
   (build 2).

### Added

- Launch argument `--verify-run <id>`: adds ` run=<id>` to a few log lines. It is used only
  by `Scripts/verify-macos.sh` and changes nothing else in the app.
- The check script reports a leftover value of the setting in the per-Mac copy of the
  global preferences (which programs that read the full preference list see first) and, in
  the full run, removes it after asking.
- The report ends with a verdict on switching at once: confirmed by your scrolling test,
  not confirmed, not available on this macOS, or not tested.
- The log line `MENU_TOGGLE` for a switch made from the menu, so that it is not mistaken
  for a left click on the icon.

### Privacy

No new permissions, no input monitoring and no system-level changes. The check script
quits and reopens a running copy of the app under your own account and asks for no password.

### Sources consulted on 17 December 2026

- Apple, `kCFPreferencesAnyHost`: https://developer.apple.com/documentation/corefoundation/kcfpreferencesanyhost
- Apple open source CoreFoundation, `CFPreferences.c` and `CFApplicationPreferences.c`:
  https://github.com/apple-oss-distributions/CF
- Shadowfacts, "Scroll Switcher" (reverse engineering of the Mouse settings pane):
  https://shadowfacts.net/2021/scrollswitcher
- OneThingLab, "macOS: Change scrolling mode from Swift":
  https://blog.onethinglab.com/macos-change-scrolling-mode-from-swift
- "Natural", an open source menu bar app for the same purpose:
  https://github.com/davidalecrim1/natural
- `log` and `codesign` man pages: https://keith.github.io/xcode-man-pages/log.1.html and
  https://keith.github.io/xcode-man-pages/codesign.1.html

### Tests run for this revision (Linux, without Apple's toolchain)

- `Scripts/verify-macos.sh` was run 19 times in a pseudo-terminal against stand-ins for
  `defaults`, `log`, `open`, `pgrep`, `pkill`, `ps`, `swiftc` and the system information
  tools. The scenarios cover the passing run of every mode, a tool that does not write,
  the missing private function, a leftover per-Mac value, a scrolling test that disagrees,
  no click, clicks without a change of the setting, a setting written to the per-Mac copy,
  clicks and changes that disagree, a late log, a missing log tool, a missing app, a copy
  of the app that is already open, an unknown option and `--loop`. All 19 passed.
- ShellCheck (warnings and errors) on the three shell scripts: no findings.
- The six Swift files parse without a syntax error (tree-sitter). This is a syntax check,
  not a compile.
- `Info.plist` reads back as a property list; every identifier in the Xcode project is
  defined and every listed file exists.

### Still requiring macOS 27.3

- `Scripts/build.sh` (first compile with Apple's toolchain) and opening the app.
- `defaults read -g com.apple.swipescrolldirection` shows the new value right after a click.
- The scroll direction really changes at once, without logging out.
- `setSwipeScrollDirection` exists on this macOS (the app says so when it is missing).
- Right click and Control click open the menu without switching.

## Revision 3 (review package)

- All live `CFPreferences` calls were changed to
  `kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost`
  (reversed again in 1.1.0, see above).
- `StatusBarController.swift` writes `TOGGLE_REQUESTED` to the log when a left click on the
  menu bar icon reaches the toggle handler; `verify-macos.sh` counted these lines.
- The verification notes were split into what was checked on Linux and what needs macOS.
