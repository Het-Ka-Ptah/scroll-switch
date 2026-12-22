# Scroll Switch

A minimal, open-source macOS menu bar app by [HETKAPTAH](https://hetkaptah.com) that switches macOS's global **Natural Scrolling** setting with one click.

Natural Scrolling **on** is **Trackpad Mode**; off is **Mouse Mode**. One icon in the menu bar, no Dock icon, no clutter, and no special permissions required. Built with Swift and AppKit only.

![Scroll Switch switching between Trackpad Mode and Mouse Mode](docs/assets/scroll-switch-demo.gif)

---

## Features

- **One-click toggle:** Left-click the menu bar icon to switch scrolling direction immediately and show a subtle HUD banner with the active mode.
- **Live menu bar icon:** Switches cleanly between a trackpad symbol and a mouse symbol to reflect the current mode.
- **Manual update check:** "Check for Updates…" in the right-click menu compares your version with the latest one listed on the app's webpage. It runs **only when you click it** — the app never phones home on its own and sends nothing.
- **Secondary menu:** Right-click (or Control/Option-click) the icon to see the active mode, toggle manually, enable optional **Launch at Login**, open the About panel, visit the app webpage, or view the source on GitHub.
- **Universal Binary:** Runs natively on both **Apple Silicon** (`arm64`) and **Intel** (`x86_64`) Macs running **macOS 13.0 or later**.
- **Verified read-back:** Reads the real system preference before and after every switch and never claims success unless verified.
- **Zero special permissions:** Does not ask for Accessibility, Input Monitoring, Full Disk Access, or network access beyond the manual update check.

---

## Download & Install

1. Download the latest `ScrollSwitch-<version>-universal.dmg` from [GitHub Releases](https://github.com/Het-Ka-Ptah/scroll-switch/releases/latest) or the [app webpage](https://hetkaptah.com/apps/scroll-switch/).
2. Optional but recommended: verify the file against `SHA256SUMS.txt` published with the release (`shasum -a 256 ScrollSwitch-<version>-universal.dmg`).
2. Open the `.dmg` file and drag **Scroll Switch** into your **Applications** folder.
3. **First-time opening (important for free open-source builds):**
   Because this free release is not signed with a paid Apple Developer ID certificate, macOS Gatekeeper will show a warning the first time you open it. To allow it safely once:
   - Open **Applications**, **Right-click** (or Control-click) **Scroll Switch**, choose **Open**, and click **Open** again in the dialog.
   - Alternatively, if macOS blocks it, go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
4. Look for the Scroll Switch icon in the right side of your menu bar. It stays out of your Dock and runs quietly in the background.

---

## Permissions & Privacy

Scroll Switch requests **no** permissions: no Accessibility, no Input Monitoring, no Full Disk Access, no automation.

- It is intentionally **not sandboxed** (sandboxed apps cannot modify the system-wide scrolling preference) and requests **no entitlements**.
- It only reads and updates the current user's `com.apple.swipescrolldirection` preference and stores the position of its own menu bar icon.
- **Launch at Login** is off by default and uses Apple's public `ServiceManagement` API (`SMAppService`) only if you enable it.
- The app's **only** network access is the update check, and it happens **only when you choose "Check for Updates…"**: one plain HTTPS GET of a small version file (`version.json`) from the app's own webpage. Nothing is uploaded, nothing is tracked, and no automatic or periodic connections are ever made.

---

## Compatibility

Tested and verified on Apple Silicon (`arm64`) running **macOS 27.3**.

Instant switching without logging out relies on Apple's `PreferencePanesSupport.framework` (`setSwipeScrollDirection`), the same mechanism System Settings uses. If a future macOS release removes that private function, Scroll Switch still saves your preference honestly and notifies you that a log out is needed to apply it.

---

## Build from Source

Requires macOS with Xcode or the Command Line Tools (`xcode-select --install`).

```sh
Scripts/build.sh          # Builds Universal app bundle, versioned DMG, and SHA-256 checksum
Scripts/build.sh --poc    # Also builds build/scroll-poc (CLI verification tool)
```

`build.sh` uses `xcodebuild` when available and falls back to `swiftc` otherwise, creating a Universal (`arm64` + `x86_64`) ad-hoc signed app bundle with no developer account required.

---

## Verify on Your Mac

```sh
Scripts/build.sh
Scripts/verify-macos.sh              # Full check: switches, live scroll check, 20 toggles, menu bar click test
Scripts/verify-macos.sh --auto       # Automatic checks only
Scripts/verify-macos.sh --watch      # Menu bar click test only
```

The verification script compiles `build/scroll-poc` from `Sources/ScrollDirection.swift` and cross-checks every switch with `defaults read -g com.apple.swipescrolldirection`.

| Exit Status | Meaning |
| --- | --- |
| `0` | Every check that was requested passed |
| `1` | A check failed, or the click test could not run |
| `64` | Click test: no left click reached the app |
| `65` | Clicks reached the app, but the stored setting never changed |
| `66` | Clicks and setting changes do not agree |

---

## Uninstall

Turn **Launch at Login** off in the app's menu if enabled, quit the app, and drag **Scroll Switch** from Applications to the Trash — or run `Scripts/uninstall.sh`. Your scrolling preference is left untouched.

---

## Project Layout

```text
Sources/ScrollDirection.swift          Preference read/write and live apply
Sources/App/Launch.swift               Menu bar app entry point (.accessory)
Sources/App/StatusBarController.swift  Menu bar icon, click handling, menu, About panel
Sources/App/Banner.swift               Floating HUD confirmation banner
Sources/App/UpdateCheck.swift          Manual "Check for Updates…" (reads version.json)
Sources/App/LaunchAtLogin.swift        Optional Launch at Login (ServiceManagement)
Sources/PoC/main.swift                 Command line verification tool
Info.plist                             Bundle metadata (LSUIElement = true)
Resources/AppIcon.icns                 App icon
Scripts/                               build.sh, verify-macos.sh, uninstall.sh
ScrollSwitch.xcodeproj                 Xcode project
site/                                  Files to upload to hetkaptah.com/apps/scroll-switch/
```

---

## Support

Scroll Switch is free, and donations are entirely optional. If it is useful to
you and you would like to support development and future free apps, visit:

https://hetkaptah.com/apps/scroll-switch/support/

The same page is one click away inside the app: right-click the menu bar icon
and choose **Support Scroll Switch…**.

---

## License & Copyright

Released under the **GNU General Public License v3** — see [LICENSE](LICENSE)
for the full text.

What that means in practice:

- You are free to run, study, modify and redistribute Scroll Switch.
- Any modified version you distribute must also be licensed under **GPL v3**
  and with its complete source code, so forks can never become closed-source
  commercial products.
- Optional donations are welcome and do not change any of the above.

Copyright © 2026 **[HETKAPTAH](https://hetkaptah.com)**.

- App webpage: https://hetkaptah.com/apps/scroll-switch/
- Source repository: https://github.com/Het-Ka-Ptah/scroll-switch
- Support: https://hetkaptah.com/apps/scroll-switch/support/
