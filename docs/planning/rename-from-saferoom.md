# Rename checklist (phase 0)

Code still uses SafeRoom names until this checklist completes. Do **not** start phase 1 filter logic before identities are stable (signing, MDM, designated requirements).

## Bundle and product IDs (proposed)

| Item | SafeRoom | Hall Pass |
|------|----------|----------|
| App | `com.oldsalt.saferoom` | `com.oldsalt.hallpass` |
| System extension | `com.oldsalt.saferoom.dnsproxy` | `com.oldsalt.hallpass.netd` |
| Mach service | `$(TEAM).$(APP).dnsproxy` | `$(TEAM).$(APP).netd` |
| Support dir | `/Library/Application Support/SafeRoom/` | `/Library/Application Support/HallPass/` |
| Log subsystem | `com.oldsalt.saferoom` | `com.oldsalt.hallpass` |

## Xcode / repo

- [ ] `project.yml`: rename targets `SafeRoom` → `HallPass`, `SafeRoomDNSProxy` → `HallPassNetd`
- [ ] Swift package `SafeRoomCore` → `HallPassCore` (or keep module name temporarily with typealias — prefer clean rename)
- [ ] `Config/Identity.xcconfig`: `HALLPASS_*` macros
- [ ] App display name, icons, usage strings
- [ ] `Extension/Resources/Info.plist`: add `com.apple.networkextension.filter-data` to `NEProviderClasses`
- [ ] Entitlements: network extension filter + existing DNS proxy entitlements
- [ ] `tools/package.sh`, `tools/release.sh`, `mdm/*.in`
- [ ] Jamf EA script and `--jamf` JSON field names (version string reports `HallPass`)

## MDM artifacts

- [ ] `hallpass.mobileconfig.in` (system extensions + DNS + web content filter)
- [ ] Retire or rename `saferoom-bypass-controls` → `hallpass-bypass-controls`
- [ ] Generate **two** designated requirements in package build

## Docs split

- [ ] Hall Pass README (done) — planning index
- [ ] SafeRoom-specific threat model: copy to `docs/threat-model.md` and extend with socket sections when implementing
- [ ] Do not delete upstream SafeRoom repo references in LICENSE

## Git

- [ ] Remote: `just-an-oldsalt/oldpass` (private)
- [ ] Optional: add `README` badge “forked from SafeRoom @ commit …”

## Verification

```sh
make test
make package   # signing environment required
# VM: install profile trio + package; --status shows both providers
```