#!/bin/bash
#
# verify-macos.sh — checks on YOUR Mac that switching the scroll direction really works.
#
#   Scripts/verify-macos.sh            full check: switches the setting several times,
#                                      asks you to scroll after each switch, toggles 20 times
#                                      automatically, then watches you click the menu bar icon
#   Scripts/verify-macos.sh --auto     no questions, only the automatic checks
#   Scripts/verify-macos.sh --loop 100 automatic toggles with a different count
#   Scripts/verify-macos.sh --watch    only the click test on the menu bar icon
#
# It builds build/scroll-poc, a small command line tool compiled from the same
# Sources/ScrollDirection.swift as the menu bar app. After every switch the
# script reads the preference back with `defaults read -g`, which reads the file
# System Settings uses (~/Library/Preferences/.GlobalPreferences.plist).
#
# Nothing is taken on trust: a step only counts as passed when the system reports
# the new value, and, in the full run, when your own scrolling test agrees.
# The report is written to build/verification-report.txt.
#
# Exit status: 0 every check that was requested passed; 1 a check failed, or the click
# test could not run; 64 click test: no left click reached the app; 65 clicks, but the
# stored setting never changed; 66 the clicks and the setting changes do not agree.

set -u

cd "$(dirname "$0")/.." || exit 1
PROJECT_DIR="$(pwd)"
BUILD_DIR="$PROJECT_DIR/build"
POC="$BUILD_DIR/scroll-poc"
REPORT="$BUILD_DIR/verification-report.txt"
WATCH_LOG="$BUILD_DIR/click-test.txt"
KEY="com.apple.swipescrolldirection"
BUNDLE="ScrollSwitch"
SUBSYSTEM="app.scrollswitch.mac"

# Result of the click test (section 6): pass, no_click, no_pref, mismatch, not_run or
# undetermined. It stays empty when the click test was not requested (--auto).
CLICK_OUTCOME=""
CLICK_STATUS=0

say() { printf '%s\n' "$*"; }
record() { say "$*" >>"$REPORT"; say "$*"; }

MODE="full"
LOOP=20
while [ $# -gt 0 ]; do
    case "$1" in
        --auto) MODE="auto" ;;
        --watch) MODE="watch" ;;
        --loop) LOOP="${2:-20}"; shift ;;
        --loop=*) LOOP="${1#--loop=}" ;;
        -h|--help)
            say "Usage: Scripts/verify-macos.sh [--auto | --watch] [--loop N]"
            exit 0 ;;
        *) echo "Unknown option: $1"; exit 64 ;;
    esac
    shift
done
case "$LOOP" in ''|*[!0-9]*|0*) LOOP=20 ;; esac

# `defaults read -g KEY` prints 1 (Natural Scrolling on, Trackpad Mode) or 0 (Mouse Mode).
stored_default() { defaults read -g "$KEY" 2>/dev/null || say unset; }
# The same key in the per-Mac copy of the global domain (ByHost). System Settings keeps this
# setting in the all-Macs file that stored_default reads, so a value here was written by a
# program to the wrong file. It is only read here, to report it.
stored_byhost() { defaults -currentHost read -g "$KEY" 2>/dev/null || say unset; }
mode_name() {
    if [ "$1" = "1" ]; then say "Trackpad Mode (Natural Scrolling On)"
    elif [ "$1" = "0" ]; then say "Mouse Mode (Natural Scrolling Off)"
    else say "unset (macOS then uses Natural Scrolling on)"; fi
}
value_for() { [ "$1" = "on" ] && say 1 || say 0; }

mkdir -p "$BUILD_DIR"
: >"$REPORT"

if [ "$(uname -s)" != "Darwin" ]; then
    say "This script must run on macOS. It was started on $(uname -s)."
    exit 1
fi
if ! command -v swiftc >/dev/null 2>&1; then
    say "Swift is not installed on this Mac. Install it with:  xcode-select --install"
    exit 1
fi

record "Scroll Switch — verification report"
record "Date:    $(date '+%Y-%m-%d %H:%M')"
record "Mac:     $(sysctl -n hw.model 2>/dev/null || say unknown) ($(uname -m))"
record "macOS:   $(sw_vers -productVersion), build $(sw_vers -buildVersion)"
record "Script:  $MODE mode"
record ""

say "Compiling the proof of concept (scroll-poc) from the app's own source ..."
if ! swiftc -O -swift-version 5 Sources/ScrollDirection.swift Sources/PoC/main.swift -o "$POC" 2>"$BUILD_DIR/poc-build.log"; then
    say "Could not build scroll-poc. Last lines of build/poc-build.log:"
    tail -n 15 "$BUILD_DIR/poc-build.log" | sed 's/^/    /'
    exit 1
fi
say "Done."

START_MODE=""                          # "trackpad" or "mouse"; the tool prints "mode=trackpad natural_scrolling=on"
START_CMD=""
START_SET="yes"                       # was the preference present before the test?
[ "$(stored_default)" = "unset" ] && START_SET="no"
START_MODE="$("$POC" status | sed -n 's/^mode=\([^ ]*\) .*/\1/p')"
[ "$START_MODE" = "trackpad" ] && START_CMD="on"
[ "$START_MODE" = "mouse" ] && START_CMD="off"
restore_start() {
    # Put back exactly what was there: a value, or no key at all.
    if [ "$START_SET" = "no" ]; then
        defaults delete -g "$KEY" >/dev/null 2>&1 || true
        return 0
    fi
    [ -n "$START_CMD" ] || return 0
    "$POC" "$START_CMD" >/dev/null 2>&1 || true
}
trap restore_start EXIT

# ---- One switch, checked from outside ------------------------------------------
# Sets VERIFIED, INSTANT, OUTER and PASS (0 = every check agreed).
switch_to() {
    local output status want
    output="$("$POC" "$1" 2>&1)"; status=$?
    sleep 0.3
    VERIFIED="$(say "$output" | sed -n 's/^preference_verified=//p')"
    INSTANT="$(say "$output" | sed -n 's/^instant_apply=//p')"
    OUTER="$(stored_default)"
    want=1; [ "$1" = "off" ] && want=0
    PASS=0
    [ "$VERIFIED" = "yes" ] || PASS=1
    [ "$OUTER" = "$want" ] || PASS=1
    [ "$status" = 0 ] || [ "$status" = 10 ] || PASS=1
}

# Prints every change of the preference, with the time, until it is stopped.
# Only for the eye: a change faster than the polling interval is not listed.
watch_changes() {
    local last value
    last="$(stored_default)"
    say "$(date '+%H:%M:%S')  watching $KEY (now $last: $(mode_name "$last"))" | tee -a "$WATCH_LOG"
    while true; do
        value="$(stored_default)"
        if [ "$value" != "$last" ]; then
            say "$(date '+%H:%M:%S')  preference is now $value: $(mode_name "$value")" | tee -a "$WATCH_LOG"
            last="$value"
        fi
        sleep 0.5
    done
}

# ---- 1. Reading the preference -------------------------------------------------
record "1. Reading the preference"
record "   scroll-poc status:                $("$POC" status 2>&1 | tr '\n' ' ')"
record "   defaults read -g $KEY: $(stored_default)"
BYHOST_VALUE="$(stored_byhost)"
record "   per-Mac copy (defaults -currentHost read -g): $BYHOST_VALUE"
if [ "$BYHOST_VALUE" != "unset" ]; then
    record "   PROBLEM: this setting also exists in the per-Mac copy of the global preferences"
    record "           (~/Library/Preferences/ByHost/.GlobalPreferences.<UUID>.plist). System Settings"
    record "           keeps it in the all-Macs file, so a program wrote this copy to the wrong file,"
    record "           and programs that read the full preference list see this copy first. Remove it with:"
    record "           defaults -currentHost delete -g $KEY"
    if [ "$MODE" = "full" ] && [ -e /dev/tty ]; then
        printf '  Remove it now? [y/N] '
        read -r answer </dev/tty 2>/dev/null || answer=""
        case "$answer" in
            y|Y|yes|YES)
                defaults -currentHost delete -g "$KEY" 2>/dev/null \
                    && record "   Removed. The per-Mac copy is now: $(stored_byhost)" ;;
        esac
    fi
fi
record ""

# ---- 2. Is the private function that applies without logging out available? ----
OUTPUT="$("$POC" reapply 2>&1)"
INSTANT_AVAILABLE="no"
[ "$(say "$OUTPUT" | sed -n 's/^instant_apply=//p')" = "yes" ] && INSTANT_AVAILABLE="yes"
record "2. Instant application (does this macOS expose the function Apple's own settings use?)"
record "   instant_apply: $INSTANT_AVAILABLE"
record "   detail:        $(say "$OUTPUT" | sed -n 's/^apply_detail=//p')"
record ""

# ---- 3. Switch and look --------------------------------------------------------
CHECKS=0
CHECKS_OK=0
HUMAN=0
HUMAN_OK=0
HUMAN_SKIPPED=0
sequence="off on off on"
[ "$MODE" = "watch" ] && sequence=""
record "3. Switching"
for target in $sequence; do
    switch_to "$target"
    CHECKS=$((CHECKS + 1))
    [ "$PASS" = 0 ] && CHECKS_OK=$((CHECKS_OK + 1))
    record "   switch to $target: read back by the tool: verified=$VERIFIED; defaults read -g: $OUTER; instant_apply: $INSTANT"
    [ "$PASS" = 0 ] || record "      PROBLEM: the system did not report the new value"
    if [ "$MODE" = "full" ] && [ "$PASS" = 0 ]; then
        answer="skip"
        say ""
        say "  Scrolling is now: $(mode_name "$(value_for "$target")")"
        if [ -e /dev/tty ]; then
            say "  Roll the mouse wheel DOWN, or swipe two fingers DOWN on the trackpad, in any window."
            printf '  What comes into view: what is ABOVE (like an iPhone) or BELOW (classic mouse wheel)? [above/below/skip] '
            read -r answer </dev/tty 2>/dev/null || answer="skip"
        fi
        seen="skip"
        case "$answer" in
            a|above|natural|n) seen="above" ;;
            b|below|classic|traditional|t|c) seen="below" ;;
        esac
        if [ "$seen" = "skip" ]; then
            HUMAN_SKIPPED=$((HUMAN_SKIPPED + 1))
            record "      your scroll check: skipped"
        else
            HUMAN=$((HUMAN + 1))
            if { [ "$seen" = above ] && [ "$target" = on ]; } || { [ "$seen" = below ] && [ "$target" = off ]; }; then
                HUMAN_OK=$((HUMAN_OK + 1))
                record "      your scroll check: $seen — matches"
            else
                record "      your scroll check: $seen — DOES NOT MATCH what was set"
            fi
        fi
    fi
done
record ""

# ---- 4. Repeated toggles --------------------------------------------------------
LOOP_FAILURES=0
if [ "$MODE" != "watch" ]; then
    record "4. Repeated toggles ($LOOP switches, every one read back)"
    target="on"
    [ "$("$POC" status | sed -n 's/.*natural_scrolling=\([^ ]*\).*/\1/p')" = "off" ] && target="off"
    i=1
    while [ "$i" -le "$LOOP" ]; do
        [ "$target" = "on" ] && target="off" || target="on"
        switch_to "$target"
        if [ "$PASS" != 0 ]; then
            LOOP_FAILURES=$((LOOP_FAILURES + 1))
            record "   switch $i to $target FAILED: verified=$VERIFIED; defaults read -g=$OUTER; instant_apply=$INSTANT"
        fi
        i=$((i + 1))
        sleep 0.15
    done
    record "   failed switches: $LOOP_FAILURES of $LOOP"
    record ""
fi
restore_start

# ---- 5. Logs -------------------------------------------------------------------
record "5. Log lines of the app and the proof of concept (last 15 minutes)"
if command -v log >/dev/null 2>&1; then
    log show --last 15m --style compact --predicate "subsystem == \"$SUBSYSTEM\"" 2>/dev/null \
        | grep -v '^Timestamp' | tail -n 40 | while read -r line; do record "   $line"; done
else
    record "   (log tool not available)"
fi
record ""

# ---- 6. Click test: the real menu bar app ---------------------------------------
# The app is opened with `--verify-run <id>` and adds ` run=<id>` to the log lines of a few
# events, so this run's lines can be told from earlier ones without reading time stamps.
CLICKS=""          # left clicks on the icon that reached the app
MENU_TOGGLES=""    # switches made from the menu (not clicks)
VERIFIED=""        # switches the app read back as saved
PREF_CHANGES=""    # changes the polling list saw
START_VALUE=""
END_VALUE=""
if [ "$MODE" = "full" ] || [ "$MODE" = "watch" ]; then
    record "6. Click test with the menu bar app"
    app=""
    for candidate in "$BUILD_DIR/$BUNDLE.app" "/Applications/$BUNDLE.app" "$HOME/Applications/$BUNDLE.app"; do
        if [ -d "$candidate" ]; then app="$candidate"; break; fi
    done
    if [ -z "$app" ]; then
        record "   $BUNDLE.app not found. Run Scripts/build.sh first, then this script again."
        CLICK_OUTCOME="not_run"
    elif [ ! -e /dev/tty ]; then
        record "   Skipped: no terminal to read from."
        CLICK_OUTCOME="not_run"
    else
        # A copy that is already open would receive the clicks instead of the build being tested.
        # It is opened again when the test is over.
        REOPEN=""
        if pgrep -x "$BUNDLE" >/dev/null 2>&1; then
            running="$(ps -o comm= -p "$(pgrep -x "$BUNDLE" | head -n 1)" 2>/dev/null)"
            running="${running%/Contents/MacOS/*}"
            if [ "$running" != "$app" ] && [ -d "$running" ]; then REOPEN="$running"; fi
            record "   Quit the copy of Scroll Switch that was already open, so that the clicks reach:"
            record "   $app"
            pkill -x "$BUNDLE" 2>/dev/null
            waited=0
            while pgrep -x "$BUNDLE" >/dev/null 2>&1 && [ "$waited" -lt 20 ]; do
                sleep 0.5
                waited=$((waited + 1))
            done
        fi
        TEST_START_EPOCH="$(date +%s)"
        RUN_ID="verify-$(date +%s)-$$"
        START_VALUE="$(stored_default)"
        START_BYHOST="$(stored_byhost)"
        if ! open "$app" --args --verify-run "$RUN_ID"; then
            record "   Could not open $app (see the message above)."
            CLICK_OUTCOME="not_run"
        else
            sleep 2
            say ""
            say "Scroll Switch is open: look for its icon at the right end of the menu bar ($(mode_name "$START_VALUE"))."
            say "LEFT click the icon once. Wait for the small banner, click again, and so on, at least 6 times."
            say "Leave System Settings closed while you do this."
            say "Every change the system reports is listed below. Press Enter here when you are done."
            : >"$WATCH_LOG"
            watch_changes >/dev/tty 2>&1 &
            WATCH_PID=$!
            read -r </dev/tty 2>/dev/null || true
            kill "$WATCH_PID" 2>/dev/null || true
            wait "$WATCH_PID" 2>/dev/null || true
            END_VALUE="$(stored_default)"
            END_BYHOST="$(stored_byhost)"
            # Quit the copy this script opened; restore_start puts the setting back when the script ends.
            pkill -x "$BUNDLE" 2>/dev/null
            PREF_CHANGES="$(grep -c 'preference is now' "$WATCH_LOG" 2>/dev/null)"
            [ -n "$PREF_CHANGES" ] || PREF_CHANGES=0

            if command -v log >/dev/null 2>&1; then
                # The unified log writes new lines to disk with a short delay, so look up to
                # three times when nothing is found yet. Only lines with this run's id count.
                LOG_WINDOW="$(( ( $(date +%s) - TEST_START_EPOCH ) / 60 + 5 ))m"
                LOG_LINES=""
                attempt=1
                while [ "$attempt" -le 3 ]; do
                    LOG_LINES="$(log show --last "$LOG_WINDOW" --style compact \
                        --predicate "subsystem == \"$SUBSYSTEM\"" 2>/dev/null | grep -F "run=$RUN_ID")"
                    [ -n "$LOG_LINES" ] && break
                    sleep 3
                    attempt=$((attempt + 1))
                done
                CLICKS="$(printf '%s\n' "$LOG_LINES" | grep -c 'TOGGLE_REQUESTED')"
                MENU_TOGGLES="$(printf '%s\n' "$LOG_LINES" | grep -c 'MENU_TOGGLE')"
                VERIFIED="$(printf '%s\n' "$LOG_LINES" | grep -c 'preference verified by read-back')"
            else
                record "   (log tool not available; the app's log lines cannot be read)"
            fi
            if [ -n "$REOPEN" ]; then
                open "$REOPEN" && record "   Opened your own copy of Scroll Switch again: $REOPEN"
            fi

            # 1 is Natural Scrolling on; an unset key counts as on, which is Apple's default.
            start_bit=1; [ "$START_VALUE" = "0" ] && start_bit=0
            end_bit=1; [ "$END_VALUE" = "0" ] && end_bit=0
            expected_bit=$start_bit
            if [ -n "$CLICKS" ]; then
                flips=$((CLICKS + MENU_TOGGLES))
                [ $((flips % 2)) = 1 ] && expected_bit=$((1 - expected_bit))
            fi

            record "   App under test: $app"
            record "   Left clicks on the icon that reached the app:        ${CLICKS:-unknown}"
            record "   Switches made from the menu (not counted as clicks): ${MENU_TOGGLES:-unknown}"
            record "   Switches the app read back from the system as saved:  ${VERIFIED:-unknown}"
            record "   Changes the live list showed while you clicked:       $PREF_CHANGES"
            record "   Setting before the test: $(mode_name "$START_VALUE")"
            record "   Setting after the test:  $(mode_name "$END_VALUE")"
            record "   (the live list itself is in build/click-test.txt)"
            if [ "$END_BYHOST" != "$START_BYHOST" ]; then
                record "   PROBLEM: the per-Mac copy of the setting changed during the test ($START_BYHOST -> $END_BYHOST)."
                record "            The app must only change the all-Macs file that defaults read -g shows."
            fi

            if [ -z "$CLICKS" ]; then
                CLICK_OUTCOME="undetermined"
                record "   Click test: UNDETERMINED. The app's log lines could not be read."
            elif [ "$CLICKS" = "0" ]; then
                CLICK_OUTCOME="no_click"
                record "   Click test: NO_CLICK_DETECTED. No left click on the icon reached the app."
            elif [ "$end_bit" != "$expected_bit" ]; then
                CLICK_OUTCOME="mismatch"
                record "   Click test: MISMATCH. $CLICKS clicks and $MENU_TOGGLES switches from the menu should"
                record "                leave the setting at $(mode_name "$expected_bit"), but it is $(mode_name "$END_VALUE")."
            elif [ "$PREF_CHANGES" = "0" ]; then
                CLICK_OUTCOME="no_pref"
                record "   Click test: NO_PREF_CHANGE. You clicked, but the stored setting never changed."
                record "                (Click once, wait for the banner, then click again: the live list does not"
                record "                show two changes that are less than half a second apart.)"
            elif [ "$VERIFIED" != "$((CLICKS + MENU_TOGGLES))" ]; then
                CLICK_OUTCOME="mismatch"
                record "   Click test: MISMATCH. The app could not confirm $((CLICKS + MENU_TOGGLES - VERIFIED)) of"
                record "                its $((CLICKS + MENU_TOGGLES)) switches by reading the setting back."
            else
                CLICK_OUTCOME="pass"
                record "   Click test: PASS. $CLICKS left clicks reached the app and the setting changed accordingly."
            fi
            say ""
        fi
    fi
    record ""
fi

# ---- Summary -------------------------------------------------------------------
if [ "$MODE" = "watch" ]; then
    TOTAL=0
    TOTAL_OK=0
else
    TOTAL=$((CHECKS + LOOP))
    TOTAL_OK=$((CHECKS_OK + LOOP - LOOP_FAILURES))
fi
record "Summary"
if [ "$TOTAL" -gt 0 ]; then
    record "   Preference written and read back correctly:   $TOTAL_OK of $TOTAL switches"
else
    record "   Preference written and read back correctly:   not tested in --watch mode"
fi
if [ "$INSTANT_AVAILABLE" = "yes" ]; then
    record "   Apple's private function found and called:      yes, on this macOS"
else
    record "   Apple's private function found and called:      NO. The setting is saved, but running apps"
    record "                                                   change direction only after logging out and back in."
fi
if [ "$MODE" = "full" ]; then
    record "   Your own scrolling test agreed with the setting: $HUMAN_OK of $HUMAN ($HUMAN_SKIPPED skipped)"
fi
if [ "$HUMAN" -gt 0 ] && [ "$HUMAN_OK" = "$HUMAN" ] && [ "$INSTANT_AVAILABLE" = "yes" ]; then
    record "   Switching at once, without logging out:          CONFIRMED on this Mac by your scrolling test"
elif [ "$HUMAN" -gt 0 ]; then
    record "   Switching at once, without logging out:          NOT confirmed on this Mac ($((HUMAN - HUMAN_OK)) of"
    record "                                                   $HUMAN scrolling checks did not match the setting)"
elif [ "$INSTANT_AVAILABLE" = "no" ]; then
    record "   Switching at once, without logging out:          NOT available on this macOS"
else
    record "   Switching at once, without logging out:          not tested (run the full check to test it)"
fi
if [ -n "$CLICKS" ] || [ "$CLICK_OUTCOME" = "not_run" ] || [ "$CLICK_OUTCOME" = "undetermined" ]; then
    record "   Click test result: $CLICK_OUTCOME"
fi
record "   These results apply to macOS $(sw_vers -productVersion) ($(uname -m)) only."
record "   Report saved to: $REPORT"

# ---- Exit status ---------------------------------------------------------------
# The exit status names the first thing that went wrong.
CHECKS_FAILED=0
if [ "$TOTAL" -gt 0 ] && { [ "$TOTAL_OK" != "$TOTAL" ] || [ "$LOOP_FAILURES" != 0 ]; }; then
    CHECKS_FAILED=1
fi
if [ "$HUMAN" -gt 0 ] && [ "$HUMAN_OK" != "$HUMAN" ]; then
    CHECKS_FAILED=1
fi
case "$CLICK_OUTCOME" in
    pass) ;;
    no_click) CLICK_STATUS=64 ;;
    no_pref) CLICK_STATUS=65 ;;
    mismatch) CLICK_STATUS=66 ;;
    not_run|undetermined) CLICK_STATUS=1 ;;
esac

say ""
if [ "$CHECKS_FAILED" = 0 ] && [ "$CLICK_STATUS" = 0 ]; then
    if [ -z "$CLICK_OUTCOME" ]; then
        say "Automatic checks passed."
    else
        say "Every check that was run passed."
    fi
    exit 0
fi
if [ "$CHECKS_FAILED" = 1 ]; then
    say "At least one check FAILED. See $REPORT."
    exit 1
fi
case "$CLICK_OUTCOME" in
    no_click|no_pref|mismatch) say "The click test did not pass. See $REPORT." ;;
    *) say "The click test could not run. See $REPORT." ;;
esac
exit "$CLICK_STATUS"
