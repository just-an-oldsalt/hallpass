#!/usr/bin/env bash
# Build Hallpass.pkg for MDM deployment, from the notarized app that
# tools/release.sh produced.
#
#   tools/package.sh
#
# The package installs Hallpass.app and Hallpass Agent.app in /Applications.
# Its pre-install script
# closes an open Hallpass window, and its post-install script runs
# `Hallpass --activate`, which submits the system extension, then opens the
# window again if it was open. With the MDM
# profile (rendered from mdm/hallpass.mobileconfig.in) installed first, macOS approves the
# extension with no prompt.
#
# INSTALLER_IDENTITY: the "Developer ID Installer" identity that signs the
# package, found in the keychain by team (Config/Identity.xcconfig). Set it
# to an empty string for an unsigned package: Jamf accepts that for its own
# installs, but Gatekeeper refuses it on double-click.
#
# The MDM profiles and the Jamf script are rendered with this build's
# identity from the mdm/*.in templates into $OUT/mdm/, ready to upload. The
# templates end in .in so that nobody can upload one by mistake.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${OUT:-$HOME/Library/Caches/hallpass/release}"
APP="$OUT/Hallpass.app"
AGENT="$OUT/Hallpass Agent.app"
source "$HERE/tools/identity.sh"
INSTALLER_IDENTITY="${INSTALLER_IDENTITY-$(find_identity "Developer ID Installer")}"
[[ -z "$INSTALLER_IDENTITY" ]] || require_notary_profile
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
PKG="$OUT/Hallpass-$VERSION-$BUILD.pkg"

[[ -d "$APP" ]] || { echo "no $APP: run tools/release.sh first" >&2; exit 1; }
[[ -d "$AGENT" ]] || { echo "no $AGENT: run tools/release.sh first" >&2; exit 1; }
if /usr/libexec/PlistBuddy -c "Print :HallpassDevControls" "$APP/Contents/Info.plist" >/dev/null 2>&1; then
    echo "$APP is a DEV_CONTROLS build: a user could turn the proxy off from its window." >&2
    echo "Run tools/release.sh without DEV_CONTROLS=1, then package again." >&2
    exit 1
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/root/Applications" "$WORK/scripts"
ditto "$APP" "$WORK/root/Applications/Hallpass.app"
ditto "$AGENT" "$WORK/root/Applications/Hallpass Agent.app"

cat > "$WORK/scripts/preinstall" <<'PRE'
#!/bin/sh
# Close the Hallpass window before the bundle is replaced. A window left
# running from a replaced bundle loses its resources and code mid-run and
# shows a broken state. postinstall opens it again for the same user.
#
# Only the window is closed: command-line runs (--status, --jamf, and so on)
# are short and keep running. The extension is a separate process that
# macOS replaces on activation.
PATH=/usr/bin:/bin:/usr/sbin:/sbin
EXE=/Applications/Hallpass.app/Contents/MacOS/Hallpass
AGENT_EXE="/Applications/Hallpass Agent.app/Contents/MacOS/Hallpass Agent"
# Root-owned folder, so no other user can create or redirect the marker.
MARK=/var/run/__APP_ID__.reopen
/bin/rm -f "$MARK"
AGENT_PIDS=$(/bin/ps -axo pid=,args= | /usr/bin/awk -v exe="$AGENT_EXE" '$2 == exe { print $1 }')
if [ -n "$AGENT_PIDS" ]; then
    /bin/kill $AGENT_PIDS 2>/dev/null
    /bin/sleep 1
    /bin/kill -9 $AGENT_PIDS 2>/dev/null
fi
PIDS=$(/bin/ps -axo pid=,args= | /usr/bin/awk -v exe="$EXE" '$2 == exe && $3 !~ /^--/ { print $1 }')
[ -z "$PIDS" ] && exit 0
: > "$MARK"
/bin/kill $PIDS 2>/dev/null
for _ in 1 2 3 4 5; do
    /bin/kill -0 $PIDS 2>/dev/null || break
    /bin/sleep 1
done
/bin/kill -9 $PIDS 2>/dev/null
echo "Hallpass preinstall: closed the window ($PIDS)"
exit 0
PRE
render "$WORK/scripts/preinstall" "$WORK/scripts/preinstall.rendered"
mv "$WORK/scripts/preinstall.rendered" "$WORK/scripts/preinstall"
chmod +x "$WORK/scripts/preinstall"

cat > "$WORK/scripts/postinstall" <<'POST'
#!/bin/sh
# Submit the system extension. macOS takes the request from an app in a user
# session, so run it as the user at the console. With the MDM profile in
# place, no prompt appears.
#
# With nobody logged in, the request is tried as root, which can fail. The
# app also submits the request each time it opens. A failure here does not
# fail the install.
#
# Absolute paths only, and the app's signature is checked first, so nothing
# in the environment can substitute another program.
PATH=/usr/bin:/bin:/usr/sbin:/sbin
BUNDLE=/Applications/Hallpass.app
# Developer ID certificate, our team, the exact app. A development build fails.
REQUIREMENT='__REQUIREMENT__'
if ! /usr/bin/codesign --verify --deep --strict -R="$REQUIREMENT" "$BUNDLE"; then
    echo "Hallpass postinstall: signature check failed; not activating"
    exit 0
fi
# The folder for a local list. Only root may write it; the extension refuses
# a list file there that anyone else can write.
/bin/mkdir -p "/Library/Application Support/Hallpass"
/usr/sbin/chown root:wheel "/Library/Application Support/Hallpass"
/bin/chmod 755 "/Library/Application Support/Hallpass"
APP="$BUNDLE/Contents/MacOS/Hallpass"
USER_NAME=$(/usr/bin/stat -f %Su /dev/console)
if [ -n "$USER_NAME" ] && [ "$USER_NAME" != "root" ] && [ "$USER_NAME" != "loginwindow" ]; then
    USER_ID=$(/usr/bin/id -u "$USER_NAME")
    /bin/launchctl asuser "$USER_ID" /usr/bin/sudo -u "$USER_NAME" "$APP" --activate
    echo "Hallpass postinstall: --activate exited $?"
    # preinstall closed an open window: open the new one.
    if [ -f "/var/run/__APP_ID__.reopen" ]; then
        /bin/launchctl asuser "$USER_ID" /usr/bin/sudo -u "$USER_NAME" /usr/bin/open -a "$BUNDLE"
    fi
    AGENT_BUNDLE="/Applications/Hallpass Agent.app"
    AGENT_REQ='__AGENT_REQUIREMENT__'
    if [ -d "$AGENT_BUNDLE" ] && /usr/bin/codesign --verify --deep --strict -R="$AGENT_REQ" "$AGENT_BUNDLE"; then
        /bin/launchctl asuser "$USER_ID" /usr/bin/sudo -u "$USER_NAME" /usr/bin/open -g -a "$AGENT_BUNDLE"
        echo "Hallpass postinstall: started Hallpass Agent"
    fi
else
    "$APP" --activate
    echo "Hallpass postinstall: --activate exited $?"
fi
/bin/rm -f "/var/run/__APP_ID__.reopen"
exit 0
POST
render "$WORK/scripts/postinstall" "$WORK/scripts/postinstall.rendered"
mv "$WORK/scripts/postinstall.rendered" "$WORK/scripts/postinstall"
chmod +x "$WORK/scripts/postinstall"

# Keep the bundle where we put it: no relocation to a copy elsewhere.
pkgbuild --analyze --root "$WORK/root" "$WORK/components.plist" >/dev/null
/usr/libexec/PlistBuddy -c "Add :0:BundleIsRelocatable bool false" "$WORK/components.plist"

SIGN=()
[[ -n "$INSTALLER_IDENTITY" ]] && SIGN=(--sign "$INSTALLER_IDENTITY")
pkgbuild --root "$WORK/root" --component-plist "$WORK/components.plist" \
    --scripts "$WORK/scripts" --identifier "$APP_ID.pkg" \
    --version "$VERSION.$BUILD" --install-location / ${SIGN[@]+"${SIGN[@]}"} "$PKG"

if [[ -n "$INSTALLER_IDENTITY" ]]; then
    xcrun notarytool submit "$PKG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$PKG"
fi
mkdir -p "$OUT/mdm"
for f in hallpass.mobileconfig hallpass-bypass-controls.mobileconfig jamf-extension-attribute.sh; do
    render "$HERE/mdm/$f.in" "$OUT/mdm/$f"
done
plutil -lint "$OUT/mdm/"*.mobileconfig >/dev/null

# Every placeholder must be filled in.
if grep -n '__[A-Z_]*__' "$OUT/mdm/"*; then
    echo "error: unfilled placeholders in $OUT/mdm/" >&2; exit 1
fi
# The profile's ProviderDesignatedRequirement must match the extension that
# ships in this package, or the proxy never starts on the fleet.
EXT_REQ=$(plutil -extract PayloadContent.1.ProviderDesignatedRequirement raw "$OUT/mdm/hallpass.mobileconfig")
FILTER_REQ=$(plutil -extract PayloadContent.2.FilterDataProviderDesignatedRequirement raw "$OUT/mdm/hallpass.mobileconfig")
EXT_BUNDLE="$APP/Contents/Library/SystemExtensions/$EXT_ID.systemextension"
if ! codesign --verify -R="$EXT_REQ" "$EXT_BUNDLE"; then
    echo "error: ProviderDesignatedRequirement does not match $EXT_BUNDLE" >&2; exit 1
fi
if [[ "$FILTER_REQ" != "$EXT_REQ" ]]; then
    echo "error: FilterDataProviderDesignatedRequirement does not match ProviderDesignatedRequirement" >&2
    exit 1
fi
if ! codesign --verify -R="$FILTER_REQ" "$EXT_BUNDLE"; then
    echo "error: FilterDataProviderDesignatedRequirement does not match $EXT_BUNDLE" >&2; exit 1
fi
# The sample policy values must be replaced before the profile is uploaded.
# Not fatal: many admins edit ProviderConfiguration in the MDM instead.
if grep -nE 'example\.com|REPLACE-WITH|yourcompany|example-partner' "$OUT/mdm/hallpass.mobileconfig"; then
    echo "WARNING: $OUT/mdm/hallpass.mobileconfig still holds the sample policy values above." >&2
    echo "WARNING: Replace them, here or in your MDM, before you deploy it." >&2
fi
echo "Package: $PKG"
echo "MDM files: $OUT/mdm/"
