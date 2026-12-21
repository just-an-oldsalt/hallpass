# Phase 1 validation record

Sign-off tests for list-driven DNS blocking and IPv4 socket enforcement. Run against **`/Applications/Hallpass.app`** built with **`make release`** (Developer ID), not the Xcode Debug app. SafeRoom DNS proxy must be **off**. Turn **protection on** in the app or via `--enable-*` before testing.

## Environment

| Field | Value |
|-------|--------|
| Date | 2025-12-20 |
| macOS | (fill on sign-off) |
| Hallpass version | `Hallpass --status` → `version` field |
| Install source | `/Applications` from release cache or pkg |
| Extension state | `systemextensionsctl list` → `com.oldsalt.hallpass.netd` activated enabled |

## Matrix

| # | Case | Steps | Expected | Result |
|---|------|--------|----------|--------|
| 1 | Status healthy | `Hallpass --status` | Exit 0, JSON with `list` and policy | PASS on dev Mac 2025-12-20 |
| 2 | Local monitor DNS | `make install-test-list`, `--enable-local-monitor`, `dig +short example.com` | Resolves; `policy.monitorOnly` true; `domainRules` ~1 | PASS |
| 3 | Local enforce DNS | `--enable-local`, `dig example.com` | NXDOMAIN; no `monitorOnly` in policy | PASS |
| 4 | Socket monitor | Monitor on, `nc -z -w 2 198.51.100.1 443` | Connect may fail (TEST-NET); `socketWouldBlock` rises | PASS |
| 5 | Socket enforce | `--enable-local`, then `nc -z -w 2 198.51.100.1 443` | `socketBlocked` rises (not `socketWouldBlock` alone) | PASS 2025-12-20 via `/Applications` after `make install` |
| 6 | Cookbook DNS | `--enable-cookbook`, `dig 0-google.com` | NXDOMAIN | (optional) |
| 7 | Jamf line | `Hallpass --jamf` | `MONITOR` or `OK` with domains/ranges and version | PASS (MONITOR) |
| 8 | IPv6 | Connect to listed name over IPv6 only | **Not blocked** in phase 1 | Documented |
| 9 | VPN reconnect | Connect/disconnect fleet VPN | DNS + sockets still sane | (fill) |

## Known phase 1 limits

- **IPv6** socket paths are not enforced; document in [threat-model.md](threat-model.md).
- **`NEFilterSocketFlow`** on the current SDK does not expose `sourceAppSigningIdentifier`; socket block alerts show IP only (DNS alerts may include signing ID).
- **Extension activated** ≠ DNS proxy running until protection is enabled (`--status` exit 2 = proxy not started).
- **TEST-NET** (`198.51.100.0/24`) is safe for `nc`/`curl` tests; no route required for the filter to verdict flows.

## Phase 0 smoke (one-time)

- [x] `com.oldsalt.hallpass` app and `com.oldsalt.hallpass.netd` in tree and signed
- [x] MDM template `mdm/hallpass.mobileconfig.in` includes DNS proxy + content filter designated requirements
- [x] `make test` green

## Install updated build

After `make release`:

```sh
make install
```

(`make update` runs release and install.) See [building.md](building.md).

### If install says Operation not permitted

macOS often locks the bundle while **Hallpass** or **Hallpass Agent** is running, or while the **netd** system extension is active.

1. Quit the Hallpass window and the menu-bar agent.
2. Optional: `pkill -f "Hallpass Agent"`; wait a few seconds.
3. **System Settings → General → Login Items & Extensions → Network Extensions** — turn **Hallpass** off temporarily.
4. Run `make install` again (it removes old bundles before copy).

5. Turn Network Extensions **Hallpass** back on, open the app, enable protection.

Or rebuild and install the pkg (preinstall closes the GUI for you):

```sh
make release package
sudo installer -pkg ~/Library/Caches/hallpass/release/Hallpass-*.pkg -target /
```

### Validate before `/Applications` is updated

Policy saves use the **binary you run**. To test a fresh release build without replacing `/Applications` yet:

```sh
REL=~/Library/Caches/hallpass/release/Hallpass.app/Contents/MacOS/Hallpass
$REL --enable-local
nc -z -w 2 198.51.100.1 443
$REL --status | plutil -p - | grep socketBlocked
```

`--activate` still requires the app in `/Applications`; `--enable-*` and `--status` work from the cache binary when the extension is already active.

## Sign-off

When rows 1–7 are PASS on a release build and row 9 is documented, Phase 1 is **closed** for fleet use. Phase 2 (Workshop `RulesURL`) remains planning-only.