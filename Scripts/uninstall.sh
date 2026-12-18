#!/bin/bash
#
# uninstall.sh — removes Scroll Switch from this Mac.
#
#   Scripts/uninstall.sh
#
# It quits the app, turns Launch at Login off (if it was on), deletes
# ScrollSwitch.app from /Applications, ~/Applications and the project's build
# folder, and deletes the app's own settings (where the menu bar icon was).
# Your scrolling preference itself is left exactly as it is.

set -u

say() { printf '%s\n' "$*"; }

cd "$(dirname "$0")/.." || exit 1
PROJECT_DIR="$(pwd)"
BINARY="ScrollSwitch"
PLIST_DOMAIN="app.scrollswitch.mac"
KEY="com.apple.swipescrolldirection"

if [ "$(uname -s)" != "Darwin" ]; then
    say "This script must run on macOS. It was started on $(uname -s)."
    exit 1
fi

say "This removes Scroll Switch from this Mac."
say "Your scrolling setting is not changed by it."
if [ -t 0 ]; then
    printf 'Press Enter to continue (Control-C to stop). '
    read -r _
    say ""
fi

removed=0
for app in "/Applications/ScrollSwitch.app" "$HOME/Applications/ScrollSwitch.app" "$PROJECT_DIR/build/ScrollSwitch.app"; do
    [ -d "$app" ] || continue
    executable="$app/Contents/MacOS/$BINARY"

    # 1. Quit the running app (it keeps no unsaved state).
    pkill -x "$BINARY" 2>/dev/null
    if [ -n "$(pgrep -x "$BINARY" 2>/dev/null)" ]; then
        sleep 1
        pkill -9 -x "$BINARY" 2>/dev/null
    fi

    # 2. Turn Launch at Login off, so no broken entry stays in Login Items.
    if [ -x "$executable" ]; then
        "$executable" --unregister-login-item >/dev/null 2>&1 || true
    fi

    # 3. Delete the app.
    if rm -rf "$app" 2>/dev/null; then
        say "Removed $app"
        removed=1
    else
        say "Could not remove $app. Drag it to the Trash in Finder."
    fi
done
[ "$removed" = 1 ] || say "ScrollSwitch.app was not found in /Applications, ~/Applications or the build folder."

# 4. The app's own settings (the position of its menu bar icon).
if defaults delete "$PLIST_DOMAIN" >/dev/null 2>&1; then
    say "Removed Scroll Switch's own settings ($PLIST_DOMAIN)"
fi

if [ "$removed" = 0 ]; then
    say ""
    say "If Launch at Login had been turned on, macOS may still list Scroll Switch under"
    say "System Settings > General > Login Items > 'Allow in the Background'. Select it there"
    say "and remove it with the '–' button if it is shown as not found."
fi

value="$(defaults read -g "$KEY" 2>/dev/null || say unset)"
case "$value" in
    1) mode="Trackpad Mode (Natural Scrolling On)" ;;
    0) mode="Mouse Mode (Natural Scrolling Off)" ;;
    *) mode="unset (macOS uses Natural Scrolling on)" ;;
esac
say ""
say "Done. Your scrolling setting is unchanged: $mode."
