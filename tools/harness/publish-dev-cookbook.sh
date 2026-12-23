#!/usr/bin/env bash
# Publishes Hallpass harness rules and list overlay to cookbook-dev R2.
#
#   tools/harness/publish-dev-cookbook.sh
#
# Needs: npx wrangler login, network. Copies prod list via seed if dev list
# missing is not handled here — run cookbook tools/seed-dev-bucket.sh first,
# or this script only patches list when list.txt already exists in dev.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HARNESS="$(cd "$(dirname "$0")" && pwd)"
DST="${COOKBOOK_BUCKET:-cookbook-dev}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

RULES="$HARNESS/cookbook-dev-rules.json"
OVERLAY="$HARNESS/list-overlay.txt"
SHA_FILE="$TMP/rules.json.sha256"
shasum -a 256 "$RULES" | awk '{print $1}' > "$SHA_FILE"

echo "put $DST/rules.json"
npx wrangler r2 object put "$DST/rules.json" --file "$RULES" --remote
echo "put $DST/rules.json.sha256"
npx wrangler r2 object put "$DST/rules.json.sha256" --file "$SHA_FILE" --remote

LIST_LOCAL="$TMP/list.txt"
if npx wrangler r2 object get "$DST/list.txt" --file "$LIST_LOCAL" --remote 2>/dev/null; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    if ! grep -Fxq "$line" "$LIST_LOCAL"; then
      echo "$line" >> "$LIST_LOCAL"
      echo "appended list line: $line"
    fi
  done < "$OVERLAY"
  shasum -a 256 "$LIST_LOCAL" | awk '{print $1}' > "$TMP/list.txt.sha256"
  npx wrangler r2 object put "$DST/list.txt" --file "$LIST_LOCAL" --remote
  npx wrangler r2 object put "$DST/list.txt.sha256" --file "$TMP/list.txt.sha256" --remote
  echo "updated list.txt (+ overlay) and sha256"
else
  echo "warn: no list.txt in r2://$DST — run cookbook tools/seed-dev-bucket.sh first" >&2
fi

echo "published harness to https://cookbook-dev.oldsalt.zone/"