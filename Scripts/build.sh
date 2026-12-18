#!/bin/bash
#
# build.sh — builds Scroll Switch on macOS (Universal: Apple Silicon + Intel).
#
#   Scripts/build.sh        → build/ScrollSwitch.app, build/ScrollSwitch.dmg,
#                             build/ScrollSwitch-<version>-universal.dmg, and build/SHA256SUMS.txt
#   Scripts/build.sh --poc  → also build build/scroll-poc, the command line tool that
#                             Scripts/verify-macos.sh uses to check the switching
#
# Uses Xcode's xcodebuild when it is available and falls back to swiftc, which
# is part of the Command Line Tools, otherwise. Either way the result is the
# same: a Universal (arm64 + x86_64) app bundle signed ad hoc ("Sign to Run
# Locally"), ready to be dragged into the Applications folder. No developer
# account is needed.
#
# Nothing here asks for more permissions: the app is not sandboxed (it could not
# change a global preference otherwise) and it requests no entitlements at all.

set -euo pipefail

cd "$(dirname "$0")/.."
PROJECT_DIR="$(pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP="$BUILD_DIR/ScrollSwitch.app"
DMG="$BUILD_DIR/ScrollSwitch.dmg"
VERSION="$(defaults read "$PROJECT_DIR/Info.plist" CFBundleShortVersionString 2>/dev/null || echo '1.0.0')"
RELEASE_DMG="$BUILD_DIR/ScrollSwitch-${VERSION}-universal.dmg"
CHECKSUMS="$BUILD_DIR/SHA256SUMS.txt"
XCODE_DIR="$BUILD_DIR/xcode"
POC="$BUILD_DIR/scroll-poc"

say() { printf '%s\n' "$*"; }

# Options are read before anything is built, so a typo stops the script at once.
WITH_POC="no"
while [ $# -gt 0 ]; do
    case "$1" in
        --poc) WITH_POC="yes" ;;
        -h|--help)
            say "Usage: Scripts/build.sh [--poc]"
            say "  --poc  also build build/scroll-poc, the command line tool Scripts/verify-macos.sh uses"
            exit 0 ;;
        *) say "Unknown option: $1 (only --poc is recognised)."; exit 64 ;;
    esac
    shift
done

if [ "$(uname -s)" != "Darwin" ]; then
    say "This script must run on macOS. It was started on $(uname -s)."
    exit 1
fi
if ! command -v swiftc >/dev/null 2>&1; then
    say "Swift is not installed on this Mac. Install it with:  xcode-select --install"
    exit 1
fi

build_with_xcodebuild() {
    command -v xcodebuild >/dev/null 2>&1 || return 1
    xcodebuild -version >/dev/null 2>&1 || return 1
    rm -rf "$XCODE_DIR"
    if ! xcodebuild -project ScrollSwitch.xcodeproj -target ScrollSwitch -configuration Release \
            ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
            SYMROOT="$XCODE_DIR" build >"$BUILD_DIR/xcodebuild.log" 2>&1; then
        say "xcodebuild did not succeed (last lines of build/xcodebuild.log):"
        tail -n 15 "$BUILD_DIR/xcodebuild.log" | sed 's/^/    /'
        return 1
    fi
    [ -d "$XCODE_DIR/Release/ScrollSwitch.app" ] || return 1
    rm -rf "$APP"
    ditto "$XCODE_DIR/Release/ScrollSwitch.app" "$APP"
    BUILDER="xcodebuild"
}

build_with_swiftc() {
    BUILDER="swiftc"
    local sdk tmp_dir bin_arm64 bin_x86_64
    sdk="$(xcrun --show-sdk-path)"
    tmp_dir="$(mktemp -d)"
    bin_arm64="$tmp_dir/ScrollSwitch-arm64"
    bin_x86_64="$tmp_dir/ScrollSwitch-x86_64"
    rm -rf "$APP"
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

    local sources=(
        Sources/ScrollDirection.swift
        Sources/App/LaunchAtLogin.swift
        Sources/App/Banner.swift
        Sources/App/UpdateCheck.swift
        Sources/App/StatusBarController.swift
        Sources/App/Launch.swift
    )

    # Same files as the Xcode target's Sources phase. -parse-as-library because the
    # entry point is the @main function in Launch.swift, not a main.swift file.
    # Build both arm64 (Apple Silicon) and x86_64 (Intel), then combine with lipo.
    if ! swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos13.0 -sdk "$sdk" \
        "${sources[@]}" \
        -o "$bin_arm64" \
        -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Info.plist; then
        rm -rf "$tmp_dir"
        return 1
    fi
    if ! swiftc -O -swift-version 5 -parse-as-library -target x86_64-apple-macos13.0 -sdk "$sdk" \
        "${sources[@]}" \
        -o "$bin_x86_64" \
        -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Info.plist; then
        rm -rf "$tmp_dir"
        return 1
    fi
    lipo -create "$bin_arm64" "$bin_x86_64" -output "$APP/Contents/MacOS/ScrollSwitch"
    rm -rf "$tmp_dir"

    cp Info.plist "$APP/Contents/Info.plist"
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
    printf 'APPL????' >"$APP/Contents/PkgInfo"
}

build_poc() {
    swiftc -O -swift-version 5 Sources/ScrollDirection.swift Sources/PoC/main.swift -o "$POC"
    say "Built $POC (command line tool for Scripts/verify-macos.sh)."
}

make_dmg() {
    local staging
    staging="$(mktemp -d)"
    ditto "$APP" "$staging/ScrollSwitch.app"
    xattr -cr "$staging/ScrollSwitch.app"
    ln -s /Applications "$staging/Applications"
    rm -f "$DMG" "$RELEASE_DMG"
    hdiutil create -quiet -volname "Scroll Switch" -srcfolder "$staging" -ov -format UDZO "$DMG"
    rm -rf "$staging"
    cp "$DMG" "$RELEASE_DMG"
    (cd "$BUILD_DIR" && shasum -a 256 "$(basename "$RELEASE_DMG")" >"$CHECKSUMS")
}

mkdir -p "$BUILD_DIR"
say "Building Scroll Switch (Release) with the project in $PROJECT_DIR ..."

BUILDER=""
if ! build_with_xcodebuild; then
    say "xcodebuild is not usable here; building with swiftc directly."
    build_with_swiftc
fi

# Ad hoc signature: the app is tied to this Mac's build, Gatekeeper accepts it
# locally, and no certificate or developer account is involved.
#
# The signing itself happens in a scratch folder OUTSIDE iCloud-synced
# locations: synced folders (such as ~/Documents) attach file-provider
# placeholder attributes to freshly written files, which can make codesign
# fail with "resource fork, Finder information, or similar detritus not
# allowed". Building the signature in a plain temp directory avoids that
# race entirely; the signed bundle is then copied back into build/.
SIGN_STAGE="$(mktemp -d)"
cp -R "$APP" "$SIGN_STAGE/ScrollSwitch.app"
xattr -cr "$SIGN_STAGE/ScrollSwitch.app"
codesign --force --sign - "$SIGN_STAGE/ScrollSwitch.app"
rm -rf "$APP"
ditto "$SIGN_STAGE/ScrollSwitch.app" "$APP"
rm -rf "$SIGN_STAGE"

if [ "$WITH_POC" = "yes" ]; then
    build_poc
fi

make_dmg

# ---- Check what came out of the build -----------------------------------------
# The app is only reported as built when the bundle itself passes these checks:
# a Universal (arm64 + x86_64) executable, the right Info.plist, the icon, a valid
# signature, and the disk images with checksums.
EXECUTABLE="$APP/Contents/MacOS/ScrollSwitch"
PLIST="$APP/Contents/Info.plist"
ARCHS="$(lipo -archs "$EXECUTABLE" 2>/dev/null || true)"
VERSION="$(defaults read "$PLIST" CFBundleShortVersionString 2>/dev/null || true)"
COPYRIGHT="$(defaults read "$PLIST" NSHumanReadableCopyright 2>/dev/null || true)"
BUNDLE_ID="$(defaults read "$PLIST" CFBundleIdentifier 2>/dev/null || true)"
MENU_BAR_ONLY="$(defaults read "$PLIST" LSUIElement 2>/dev/null || true)"

say ""
say "Built with:     $BUILDER"
say "App:            $APP"
say "Disk image:     $DMG"
say "Release image:  $RELEASE_DMG"
say "Checksums:      $CHECKSUMS"
say "Processor:      $ARCHS"
say "Version:        $VERSION   Bundle id: $BUNDLE_ID"
say "Copyright:      $COPYRIGHT"
say "Menu bar only (no Dock icon): LSUIElement=$MENU_BAR_ONLY"
# With --xml the entitlements come out as a property list, and nothing is written when the
# signature has none (that is not an error). Only a real <key> counts as an entitlement.
ENTITLEMENTS="could not be read"
if codesign -d --entitlements - --xml "$APP" >"$BUILD_DIR/entitlements.plist" 2>"$BUILD_DIR/entitlements.err"; then
    if grep -q '<key>' "$BUILD_DIR/entitlements.plist"; then
        ENTITLEMENTS="present"
        say "Entitlements: see build/entitlements.plist"
    else
        ENTITLEMENTS="none"
        say "Entitlements: none (no App Sandbox, no privileges of any kind)"
    fi
else
    say "Entitlements: could not be read (see build/entitlements.err)"
fi
say "Signature:"
codesign -dv "$APP" 2>&1 | sed 's/^/    /' || true
if codesign --verify --verbose=2 "$APP" >/dev/null 2>&1; then
    say "Signature check: valid"
    SIGNATURE="valid"
else
    say "Signature check: FAILED"
    SIGNATURE="failed"
fi

PROBLEM=""
case "$ARCHS" in *arm64*) ;; *) PROBLEM="$PROBLEM\n  - the executable is missing Apple Silicon (arm64): '$ARCHS'" ;; esac
case "$ARCHS" in *x86_64*) ;; *) PROBLEM="$PROBLEM\n  - the executable is missing Intel (x86_64): '$ARCHS'" ;; esac
[ "$BUNDLE_ID" = "app.scrollswitch.mac" ] || PROBLEM="$PROBLEM\n  - Info.plist is missing or has the wrong bundle id: '$BUNDLE_ID'"
[ "$MENU_BAR_ONLY" = "1" ] || PROBLEM="$PROBLEM\n  - Info.plist does not hide the app from the Dock (LSUIElement is '$MENU_BAR_ONLY')"
[ -f "$APP/Contents/Resources/AppIcon.icns" ] || PROBLEM="$PROBLEM\n  - the icon is missing from the app bundle"
[ "$SIGNATURE" = "valid" ] || PROBLEM="$PROBLEM\n  - the signature is not valid"
[ "$ENTITLEMENTS" != "present" ] || PROBLEM="$PROBLEM\n  - the app requests entitlements (see build/entitlements.plist)"
[ -s "$DMG" ] || PROBLEM="$PROBLEM\n  - the disk image was not created"
[ -s "$RELEASE_DMG" ] || PROBLEM="$PROBLEM\n  - the release disk image was not created"
[ -s "$CHECKSUMS" ] || PROBLEM="$PROBLEM\n  - the SHA-256 checksum file was not created"
if [ -n "$PROBLEM" ]; then
    say ""
    say "The app is NOT complete. Do not install it; fix these points first:"
    printf '%b\n' "$PROBLEM"
    exit 1
fi

say ""
say "The app bundle and the disk image are complete: Universal (Apple Silicon + Intel), menu bar only."
say "This does not yet say that switching works on this macOS. Run Scripts/verify-macos.sh"
say "to check that, then open build, open ScrollSwitch.dmg and drag Scroll Switch to Applications."
