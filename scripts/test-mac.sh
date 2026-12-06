# Helpers (bash and zsh) for driving the test Mac over SSH with tools built into macOS. Nothing here is part of
# VHSpaces.app: the app has no test hooks. Use:
#   ssh "$VHSPACES_TEST_HOST" "$(cat scripts/test-mac.sh); vhs_move_window TextEdit doc.txt 1490 880"
#
# Needs on the test Mac (System Settings → Privacy & Security), once:
#   Accessibility                         /usr/libexec/sshd-session
#   Screen & System Audio Recording       /usr/libexec/sshd-keygen-wrapper
#   Automation → System Events            allowed on first use

VHS_APP=~/Applications/VHSpaces.app
VHS_CLI=$VHS_APP/Contents/Resources/bin/vhspaces

vhs_events() { osascript -e "tell application \"System Events\" to $1"; }

# vhs_shot <file> [x,y,w,h]: screenshot of the screen or a rect in points.
vhs_shot() {
    if [ -n "${2:-}" ]; then screencapture -x -R "$2" "$1"; else screencapture -x "$1"; fi
}

# vhs_move_window <app> <window title> <x> <y>: move it like a drag would.
vhs_move_window() { vhs_events "tell process \"$1\" to set position of window \"$2\" to {$3, $4}"; }

# vhs_minimize_window <app> <window title>
vhs_minimize_window() {
    vhs_events "tell process \"$1\" to set value of attribute \"AXMinimized\" of window \"$2\" to true"
}

# vhs_close_window <app> <window title>: click its close button.
vhs_close_window() { vhs_events "tell process \"$1\" to click button 1 of window \"$2\"" >/dev/null; }

# vhs_open_menu / vhs_close_menu: click the VHSpaces menu bar item, press Escape.
# A mouse click at the item's position: on macOS 27 the Accessibility press (`click menu bar
# item`) no longer opens a status item's menu. In the background, because the click returns
# only when the menu closes.
vhs_open_menu() {
    local position
    position=$(vhs_events 'tell process "VHSpaces" to get position of menu bar item 1 of menu bar 1' | tr -d ' ')
    osascript -e "tell application \"System Events\" to click at {${position%,*} + 8, ${position#*,} + 8}" \
        >/dev/null 2>&1 &
    sleep 0.8
}
vhs_close_menu() { vhs_events 'key code 53'; }

# vhs_press <key code> [modifiers]: e.g. vhs_press 53 "control down, option down, command down"
vhs_press() {
    if [ -n "${2:-}" ]; then vhs_events "key code $1 using {$2}"; else vhs_events "key code $1"; fi
}
vhs_press_panic() { vhs_press 53 "control down, option down, command down"; }

# vhs_untrusted_copy: start an ad-hoc signed copy with its own bundle ID, which has no
# Accessibility permission; vhs_untrusted_cleanup quits it and forgets its permission entry.
vhs_untrusted_copy() {
    local copy=/tmp/vhs-untrusted/VHSpaces.app
    rm -rf /tmp/vhs-untrusted && mkdir -p /tmp/vhs-untrusted && cp -R "$VHS_APP" "$copy"
    plutil -replace CFBundleIdentifier -string com.vasylherman.vhspaces.untrusted "$copy/Contents/Info.plist"
    codesign --force --deep -s - "$copy" 2>/dev/null
    open -n "$copy"
}
vhs_untrusted_cleanup() {
    pkill -TERM -f /tmp/vhs-untrusted/ ; sleep 1
    tccutil reset Accessibility com.vasylherman.vhspaces.untrusted >/dev/null 2>&1
    rm -rf /tmp/vhs-untrusted
}
