#!/usr/bin/env bash
# Archive, Developer ID sign, notarize and staple Hallpass.app and Hallpass Agent.app.
#
#   tools/release.sh
#
# The identity comes from Config/Identity.xcconfig and Config/signing.local
# (see tools/identity.sh).
#
# ## Why it re-signs by hand instead of `xcodebuild -exportArchive`
#
# Under Xcode 27, xcodebuild cannot see the Apple account the Xcode app is
# signed in with, so an automatic export fails with "No Accounts". A manual
# export then refuses the Developer ID profiles because Xcode manages them.
# Signing the archived app ourselves needs neither: it only needs the
# Developer ID certificate in the keychain and the two profiles on disk.
#
# ## One-time profile setup (and renewal)
#
# In Xcode: Product > Archive, then Distribute App > Custom > Developer ID >
# Export. That creates the "Mac Team Direct Provisioning Profile" profiles
# this script embeds.
#
# ## The entitlement rewrite
#
# Development profiles offer `dns-proxy` and `content-filter-provider`.
# Developer ID profiles offer only the `-systemextension` forms. The
# entitlements files carry the plain values, so the Debug build signs, and
# this script swaps in the Developer ID values. `content-filter-provider` is
# Apple's entitlement for the filter data provider.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$HERE/tools/identity.sh"
OUT="${OUT:-$HOME/Library/Caches/hallpass/release}"
require_notary_profile
IDENTITY="${IDENTITY:-$(find_identity "Developer ID Application")}"
[[ -n "$IDENTITY" ]] || { echo "no Developer ID Application identity for team $TEAM_ID in the keychain" >&2; exit 1; }
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
ARCHIVE="$OUT/Hallpass.xcarchive"
APP="$OUT/Hallpass.app"
AGENT="$OUT/Hallpass Agent.app"
SYSEXT="$APP/Contents/Library/SystemExtensions/$EXT_ID.systemextension"

# Path of the newest profile with this exact name.
profile_named() {
    local want="$1" best="" best_date=0 p name date
    for p in "$PROFILES"/*.provisionprofile; do
        security cms -D -i "$p" > "$OUT/p.plist" 2>/dev/null || continue
        name=$(/usr/libexec/PlistBuddy -c "Print :Name" "$OUT/p.plist")
        [[ "$name" == "$want" ]] || continue
        date=$(date -j -f "%a %b %d %T %Z %Y" \
            "$(/usr/libexec/PlistBuddy -c 'Print :CreationDate' "$OUT/p.plist")" +%s)
        if (( date > best_date )); then best="$p"; best_date=$date; fi
    done
    [[ -n "$best" ]] || { echo "no profile named: $want (see header of $0)" >&2; return 1; }
    echo "$best"
}

# Same as `profile_named`, but empty when missing (agent profile is easy to forget on first export).
profile_named_optional() {
    # profile_named uses return 1; never exit (exit would kill release.sh under set -e).
    profile_named "$1" 2>/dev/null || return 0
}

# Re-sign one bundle with its current entitlements, rewritten for Developer ID.
resign() {
    local bundle="$1" profile="$2" ents="$OUT/$(basename "$1").entitlements"
    cp "$profile" "$bundle/Contents/embedded.provisionprofile"
    codesign -d --entitlements - --xml "$bundle" > "$ents" 2>/dev/null
    plutil -convert xml1 "$ents"
    sed -i '' \
        -e 's#<string>dns-proxy</string>#<string>dns-proxy-systemextension</string>#' \
        -e 's#<string>content-filter-provider</string>#<string>content-filter-provider-systemextension</string>#' \
        "$ents"
    /usr/libexec/PlistBuddy -c "Delete :com.apple.security.get-task-allow" "$ents" 2>/dev/null || true
    codesign --force --timestamp --options runtime \
        --entitlements "$ents" --sign "$IDENTITY" "$bundle"
}

# Agent has no network-extension entitlements; archive entitlements are enough
# when the Developer ID direct profile is not on disk yet.
resign_agent() {
    local bundle="$1"
    local profile
    profile=$(profile_named_optional "Mac Team Direct Provisioning Profile: $AGENT_ID")
    if [[ -n "$profile" ]]; then
        resign "$bundle" "$profile"
        return
    fi
    echo "==> no Developer ID profile for $AGENT_ID; signing with archive entitlements" >&2
    echo "    (Xcode export once with HallpassAgent in the scheme to add the profile)" >&2
    local ents="$OUT/$(basename "$1").entitlements"
    codesign -d --entitlements - --xml "$bundle" > "$ents" 2>/dev/null
    plutil -convert xml1 "$ents"
    /usr/libexec/PlistBuddy -c "Delete :com.apple.security.get-task-allow" "$ents" 2>/dev/null || true
    codesign --force --timestamp --options runtime \
        --entitlements "$ents" --sign "$IDENTITY" "$bundle"
}

cd "$HERE"
xcodegen generate >/dev/null
rm -rf "$ARCHIVE" "$APP" "$AGENT" "$OUT/Hallpass-release.zip"
mkdir -p "$OUT"

# DEV_CONTROLS=1 keeps the app's proxy buttons and -TestPolicy argument, for
# testing without MDM. Never ship such a build to a fleet: a user could turn
# the proxy off from the app window.
EXTRA=()
if [[ "${DEV_CONTROLS:-0}" == 1 ]]; then
    echo "==> DEV_CONTROLS=1: development build, not for fleet use"
    EXTRA=('SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) HALLPASS_DEV_CONTROLS')
fi

echo "==> archive"
# Do not pass -quiet: on Xcode 27 the Swift driver can report
# "exit code 0 but produced no further output" and fail the archive.
xcodebuild archive \
    -project Hallpass.xcodeproj -scheme Hallpass \
    -destination 'generic/platform=macOS' \
    -archivePath "$ARCHIVE" ${EXTRA[@]+"${EXTRA[@]}"}

echo "==> sign with $IDENTITY"
ditto "$ARCHIVE/Products/Applications/Hallpass.app" "$APP"
ARCHIVE_AGENT="$ARCHIVE/Products/Applications/Hallpass Agent.app"
[[ -d "$ARCHIVE_AGENT" ]] || { echo "no $ARCHIVE_AGENT in archive: scheme must build HallpassAgent" >&2; exit 1; }
ditto "$ARCHIVE_AGENT" "$AGENT"
# package.sh refuses an app with this marker. It goes in before the
# re-sign, so the signature seals it.
if [[ "${DEV_CONTROLS:-0}" == 1 ]]; then
    /usr/libexec/PlistBuddy -c "Add :HallpassDevControls bool true" "$APP/Contents/Info.plist"
fi
ext_profile=$(profile_named "Mac Team Direct Provisioning Profile: $EXT_ID") || exit 1
app_profile=$(profile_named "Mac Team Direct Provisioning Profile: $APP_ID") || exit 1
resign "$SYSEXT" "$ext_profile"
resign "$APP" "$app_profile"
resign_agent "$AGENT"
codesign --verify --deep --strict "$APP"
codesign --verify --deep --strict "$AGENT"

echo "==> notarize with profile $NOTARY_PROFILE"
STAGE="$OUT/notarize-staging/Applications"
rm -rf "$OUT/notarize-staging"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Hallpass.app"
ditto "$AGENT" "$STAGE/Hallpass Agent.app"
ditto -c -k "$OUT/notarize-staging/Applications" "$OUT/Hallpass-release.zip"
xcrun notarytool submit "$OUT/Hallpass-release.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
xcrun stapler staple "$AGENT"

echo "==> checks"
spctl --assess --type execute --verbose "$APP"
spctl --assess --type execute --verbose "$AGENT"
codesign -d --entitlements - "$SYSEXT" 2>/dev/null | grep -A2 networkextension

echo
echo "Release apps:"
echo "  $APP"
echo "  $AGENT"
echo "Install both in /Applications/, launch Hallpass once, then Hallpass Agent for menu bar alerts."
