#!/usr/bin/env bash
# Applies enforce-mode cookbook-dev policy (list + rules feeds).
#
#   tools/harness/apply-dev-policy.sh
#
# Uses Hallpass --enable-dev-harness (fleet and dev builds). The older
# open -n -TestPolicy path needs DEV_CONTROLS=1.

set -euo pipefail

DEV="${COOKBOOK_DEV:-https://cookbook-dev.oldsalt.zone}"
HALLPASS="${HALLPASS:-/Applications/Hallpass.app/Contents/MacOS/Hallpass}"

/usr/bin/osascript -e 'quit app "Hallpass"' 2>/dev/null || true
sleep 2

if ! "$HALLPASS" --enable-dev-harness; then
  echo "enable failed; if /Applications is an old fleet build without --enable-dev-harness, run: make release && make install" >&2
  exit 1
fi

echo "Dev harness policy enabled; waiting 15s for proxy cycle and list/rules fetch..."
sleep 15