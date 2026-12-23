# Build Hallpass under your organization

This page explains how to build, sign, and package Hallpass with your own Apple Developer account. Do this before you deploy Hallpass across a fleet. The published binaries are signed by the maintainer, and your fleet must not depend on someone else's account.

## What you need

- A Mac with macOS 15 or later, Xcode 27, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).
- An Apple Developer Program membership for your organization.
- In the keychain of that Mac: a "Developer ID Application" certificate and a "Developer ID Installer" certificate for your team.
- Xcode signed in to that team, under Settings > Apple Accounts.

## Steps

1. In `Config/Identity.xcconfig`, set `HALLPASS_TEAM_ID` to your team ID and `HALLPASS_APP_ID` to a bundle ID that you own, for example `com.example.hallpass`. The code, the entitlements, the scripts, and the MDM files all derive their names from these two lines.
2. Create a notarytool keychain profile:

   ```sh
   xcrun notarytool store-credentials saferoom-notary --apple-id <apple-id> --team-id <team-id>
   ```

3. Copy `Config/signing.local.example` to `Config/signing.local`, and set `NOTARY_PROFILE` to the profile name from step 2. Git ignores this file.
4. Create the Developer ID provisioning profiles once. In Xcode, run `make open`, archive the **Hallpass** scheme, then Distribute App > Custom > Developer ID > Export. You need direct profiles for **`com.oldsalt.hallpass`**, **`com.oldsalt.hallpass.netd`**, and **`com.oldsalt.hallpass.agent`** (archive once with the Hallpass scheme so all three targets build). When the profiles expire, export again.
5. Build:

   ```sh
   make test
   make release package
   ```

The release folder is `~/Library/Caches/hallpass/release`. It holds the signed and notarized **Hallpass.app**, **Hallpass Agent.app**, and **Hallpass-&lt;version&gt;.pkg** (both apps in `/Applications`). Its `mdm/` folder holds the two profiles and the Jamf extension attribute, with your team ID, bundle IDs, and code signature requirements filled in. Upload those copies, not the files in this repository, which hold placeholders.

Before you call Phase 1 fleet-ready, run the matrix in [phase1-validation.md](phase1-validation.md) against the `/Applications` build from this release folder.

### Local development install

After `make release`, install the signed apps into `/Applications` (not for fleet ships):

```sh
make install
```

`make install` quits **every** running Hallpass and Hallpass Agent (including an Xcode **Debug** build under DerivedData), replaces the bundles in `/Applications`, runs **`Hallpass --activate`**, and opens the installed app and agent. It needs your sudo password. If copy fails with **Operation not permitted**, turn **Hallpass** off under **System Settings → General → Login Items & Extensions → Network Extensions**, then run `make install` again.

`make update` runs `make release` and then `make install`.

### System extension upgrades (production)

Apple’s intended path for a higher `CFBundleVersion` is: ship a new app bundle, submit an activation request, return `.replace` from `actionForReplacingExtension`, and macOS stops the old extension and starts the new one **without a reboot** ([WWDC19 — System Extensions](https://developer.apple.com/videos/play/wwdc2019/702/)). Fleet installs use the same flow: `tools/package.sh` replaces `/Applications/Hallpass.app`, and the post-install script runs `Hallpass --activate`.

When the automatic swap races (common during rapid `make install` while an older build is still loaded), macOS can leave the previous build **waiting to uninstall on reboot** and status XPC fails until you restart. Hallpass mitigates that by, after a successful replace, running **deactivate → activate** once (`App/Shared/SystemExtensionInstaller.swift`), matching a pattern other Network Extension apps use when replacement is flaky. A reboot is still possible if macOS reports **activates after reboot** (for example when the old build could not be torn down in-session).

Do not rely on `systemextensionsctl uninstall` on end-user Macs while **System Integrity Protection** is on; that tool is for recovery environments. `systemextensionsctl gc` does not remove extensions that are only **waiting to uninstall on reboot**.

After install, the package starts **Hallpass Agent** once for the logged-in user (menu bar, local block notifications). Users can enable **Open at login** in the agent menu.

`make package` stops with an error if a rendered file still holds a placeholder, or if the profile's `ProviderDesignatedRequirement` does not match the extension in the package. It shows a warning if the profile still holds the sample policy values. You can replace those values in the profile or in your MDM.

The release scripts find your certificates in the keychain by team ID, so no name or account is written in the repository.

## Development builds

`make release DEV_CONTROLS=1` builds a version with buttons that turn the proxy on and off and with a `-TestPolicy` launch argument. Use it only on test Macs. A fleet build has neither. On a managed Mac, a fleet build is read-only. On a Mac with no MDM, the user can pick the list in the app (see the threat model, "Who can change the policy").

To test a policy without MDM, pass it to a development build. The keys are in [mdm.md](mdm.md). This command turns on permit-only mode in monitor mode, with a local permit list:

```sh
open /Applications/Hallpass.app --args -TestPolicy '<dict>
    <key>ListURL</key><string>https://cookbook.oldsalt.zone/list.txt</string>
    <key>MonitorOnly</key><true/>
    <key>PermitOnly</key><true/>
    <key>PermitListPath</key><string>/Library/Application Support/Hallpass/permit.txt</string>
</dict>'
```

Use the XML form when the policy holds a boolean. In the older `{ Key = value; }` form, `true` is read as a string, and Hallpass ignores it. Quit the app window first, because a running app does not read new arguments.

To serve a list from the same Mac, run `tools/list-server.py`, and use an `http://127.0.0.1` URL.

For a root-owned local file without MDM, run `make install-test-list`, then in the app choose **Try local test list (monitor mode)** or pick **Local file on this Mac** in the list editor (with **Monitor only** if you want no blocks yet).

A proxy configuration written by an earlier development build has no `ConfiguredBy` key, so the window shows that Mac as managed. To fix it, click Remove in a development build's window, or delete Hallpass in System Settings > Network > Filters & Proxies. A fleet build then shows the first run. The dev controls now add `ConfiguredBy = app` unless the test policy sets the key.

Debug builds accept `-SampleStatus YES` and `-SampleAccess firstRun`, `on`, or `off`, which show made-up data and the matching window mode, with no extension.
