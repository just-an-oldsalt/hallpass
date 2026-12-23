#!/usr/bin/env bash
# Applies enforce-mode TestPolicy against cookbook-dev (dev builds only).
#
#   tools/harness/apply-dev-policy.sh
#
# Requires HallpassDevControls in /Applications/Hallpass.app.

set -euo pipefail

DEV="${COOKBOOK_DEV:-https://cookbook-dev.oldsalt.zone}"
APP="${HALLPASS_APP:-/Applications/Hallpass.app}"

plist=$(/usr/bin/plutil -convert xml1 -o - - <<EOF
{
  ListURL = "$DEV/list.txt";
  ListSHA256URL = "$DEV/list.txt.sha256";
  RulesURL = "$DEV/rules.json";
  RulesSHA256URL = "$DEV/rules.json.sha256";
  Sha256Check = true;
  MonitorOnly = false;
}
EOF
)

/usr/bin/osascript -e 'quit app "Hallpass"' 2>/dev/null || true
sleep 2
open -n "$APP" --args -TestPolicy "$plist"
echo "TestPolicy applied; waiting 15s for proxy cycle..."
sleep 15