#!/usr/bin/env bash
# Copy Hallpass.app and Hallpass Agent.app from the release cache into
# /Applications for local development. Not for fleet or MDM use.
#
#   make install
#   make update          # make release && make install
#
# Run after make release. Needs sudo. Quits the menu-bar agent and the main
# app window, removes the old bundles, then ditto. If ditto fails with
# Operation not permitted, turn Hallpass off under System Settings →
# General → Login Items & Extensions → Network Extensions, then retry.
set -euo pipefail

PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DST_APP="/Applications/Hallpass.app"
DST_AGENT="/Applications/Hallpass Agent.app"
EXE="$DST_APP/Contents/MacOS/Hallpass"
AGENT_EXE="$DST_AGENT/Contents/MacOS/Hallpass Agent"

# sudo sets HOME to /var/root; release artifacts live in the console user's cache.
if [[ $EUID -ne 0 ]]; then
    exec sudo HALLPASS_INSTALL_SRC="$HOME/Library/Caches/hallpass/release" "$0" "$@"
fi

OUT="${OUT:-${HALLPASS_INSTALL_SRC:-$HOME/Library/Caches/hallpass/release}}"
SRC_APP="$OUT/Hallpass.app"
SRC_AGENT="$OUT/Hallpass Agent.app"

console_user="${SUDO_USER:-$(stat -f '%Su' /dev/console)}"
console_uid=$(id -u "$console_user" 2>/dev/null || echo 0)

[[ -d "$SRC_APP" ]] || { echo "no $SRC_APP — run: make release" >&2; exit 1; }
[[ -d "$SRC_AGENT" ]] || { echo "no $SRC_AGENT — run: make release (scheme must build HallpassAgent)" >&2; exit 1; }

version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$SRC_APP/Contents/Info.plist")
build=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$SRC_APP/Contents/Info.plist")
echo "==> install Hallpass $version ($build) from $OUT"

echo "==> stop running GUI and agent"
if [[ -n "$AGENT_EXE" ]] && [[ -x "$AGENT_EXE" ]]; then
    agent_pids=$(/bin/ps -axo pid=,args= | /usr/bin/awk -v exe="$AGENT_EXE" '$2 == exe { print $1 }')
    if [[ -n "${agent_pids:-}" ]]; then
        /bin/kill $agent_pids 2>/dev/null || true
        /bin/sleep 1
        /bin/kill -9 $agent_pids 2>/dev/null || true
    fi
fi
if [[ -x "$EXE" ]]; then
    gui_pids=$(/bin/ps -axo pid=,args= | /usr/bin/awk -v exe="$EXE" '$2 == exe && $3 !~ /^--/ { print $1 }')
    if [[ -n "${gui_pids:-}" ]]; then
        /bin/kill $gui_pids 2>/dev/null || true
        for _ in 1 2 3 4 5; do
            /bin/kill -0 $gui_pids 2>/dev/null || break
            /bin/sleep 1
        done
        /bin/kill -9 $gui_pids 2>/dev/null || true
    fi
fi

echo "==> remove old /Applications copies"
/bin/rm -rf "$DST_APP" "$DST_AGENT"

install_one() {
    local src=$1 dst=$2
    if ! /usr/bin/ditto "$src" "$dst"; then
        echo "error: could not copy $dst" >&2
        echo "If you see Operation not permitted, disable Hallpass under" >&2
        echo "System Settings → General → Login Items & Extensions → Network Extensions," >&2
        echo "then run make install again." >&2
        exit 1
    fi
}

echo "==> copy apps"
install_one "$SRC_APP" "$DST_APP"
install_one "$SRC_AGENT" "$DST_AGENT"

echo "==> verify signatures"
/usr/bin/codesign --verify --deep --strict "$DST_APP"
/usr/bin/codesign --verify --deep --strict "$DST_AGENT"

echo "==> done"
echo "  $DST_APP"
echo "  $DST_AGENT"
if [[ "$console_uid" -gt 0 ]]; then
    echo "Open the app to refresh the system extension, then enable protection."
    echo "CLI: $EXE --status"
fi