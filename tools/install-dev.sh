#!/usr/bin/env bash
# Copy Hallpass.app and Hallpass Agent.app from the release cache into
# /Applications for local development. Not for fleet or MDM use.
#
#   make install
#   make update          # make release && make install
#
# Run after make release. Needs sudo. Quits every running copy (including
# Xcode Debug builds under DerivedData), removes old /Applications bundles,
# ditto in the new ones, submits --activate, and opens the installed apps.
# If ditto fails with Operation not permitted, turn Hallpass off under
# System Settings → General → Login Items & Extensions → Network Extensions.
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

# shellcheck source=tools/identity.sh
source "$HERE/tools/identity.sh"
APP_REQUIREMENT=$(requirement_for "$APP_ID")
AGENT_REQUIREMENT=$(requirement_for "$AGENT_ID")

version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$SRC_APP/Contents/Info.plist")
build=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$SRC_APP/Contents/Info.plist")
echo "==> install Hallpass $version ($build) from $OUT"

# PIDs for any Hallpass menu-bar agent or main app, from /Applications or Xcode.
pids_for() {
    local pattern=$1
    /bin/ps -axo pid=,command= | /usr/bin/awk -v re="$pattern" 'match($0, re) { print $1 }'
}

kill_pids() {
    local label=$1
    shift
    local pids
    pids=$(printf '%s\n' "$@" | /usr/bin/awk 'NF' | /usr/bin/sort -u)
    [[ -z "$pids" ]] && return 0
    echo "==> stop $label ($pids)"
    /bin/kill $pids 2>/dev/null || true
    for _ in 1 2 3 4 5; do
        local alive=""
        for pid in $pids; do
            /bin/kill -0 "$pid" 2>/dev/null && alive=1
        done
        [[ -z "$alive" ]] && return 0
        /bin/sleep 1
    done
    /bin/kill -9 $pids 2>/dev/null || true
}

echo "==> stop running agents and app windows (any install path)"
agent_pids=$(pids_for '/Hallpass Agent\.app/Contents/MacOS/Hallpass Agent')
main_pids=$(pids_for '/Hallpass\.app/Contents/MacOS/Hallpass($| )')
kill_pids "Hallpass Agent" $agent_pids
kill_pids "Hallpass" $main_pids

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

launch_as_console() {
  local cmd=("$@")
  if [[ "$console_uid" -le 0 ]] || [[ "$console_user" == "root" ]] || [[ "$console_user" == "loginwindow" ]]; then
    "${cmd[@]}"
    return
  fi
  /bin/launchctl asuser "$console_uid" /usr/bin/sudo -u "$console_user" "${cmd[@]}"
}

echo "==> activate system extension and open apps"
activate_rc=0
if /usr/bin/codesign --verify --deep --strict -R="$APP_REQUIREMENT" "$DST_APP"; then
  if [[ "$console_uid" -gt 0 ]] && [[ "$console_user" != "loginwindow" ]]; then
    launch_as_console "$EXE" --activate || activate_rc=$?
  else
    "$EXE" --activate || activate_rc=$?
  fi
else
    echo "warning: $DST_APP failed Developer ID check; skipped --activate" >&2
fi
if [[ "$activate_rc" -eq 3 ]]; then
    echo "action needed: approve Hallpass in System Settings -> General -> Login Items & Extensions -> Network Extensions" >&2
fi
if [[ "$console_uid" -gt 0 ]] && [[ "$console_user" != "loginwindow" ]]; then
    launch_as_console /usr/bin/open -a "$DST_APP"
    if /usr/bin/codesign --verify --deep --strict -R="$AGENT_REQUIREMENT" "$DST_AGENT"; then
        launch_as_console /usr/bin/open -g -a "$DST_AGENT"
    fi
fi

if /usr/bin/systemextensionsctl list 2>/dev/null | /usr/bin/grep -q 'waiting to uninstall on reboot'; then
    echo "note: an older system extension is waiting to uninstall on reboot." >&2
    echo "      Until you restart, Hallpass --status may fail with" >&2
    echo "      \"Couldn't communicate with a helper application\"." >&2
    echo "      sudo systemextensionsctl gc does not clear this; reboot once." >&2
fi

echo "==> done"
echo "  $DST_APP"
echo "  $DST_AGENT"
if [[ "$console_uid" -gt 0 ]]; then
    echo "CLI: $EXE --status"
fi