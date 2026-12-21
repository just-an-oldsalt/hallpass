# Rename checklist (phase 0)

**Completed 2025-12.** SafeRoom names are gone from Swift targets and the shipping MDM templates. Keep upstream SafeRoom references only in LICENSE, upstream links, and historical planning prose.

## Bundle and product IDs

| Item | SafeRoom | Hallpass |
|------|----------|----------|
| App | `com.oldsalt.saferoom` | `com.oldsalt.hallpass` |
| System extension | `com.oldsalt.saferoom.dnsproxy` | `com.oldsalt.hallpass.netd` |
| Agent | — | `com.oldsalt.hallpass.agent` |
| Mach service | `$(TEAM).$(APP).dnsproxy` | `$(TEAM).$(APP).netd` |
| Support dir | `/Library/Application Support/SafeRoom/` | `/Library/Application Support/Hallpass/` |
| Log subsystem | `com.oldsalt.saferoom` | `com.oldsalt.hallpass` |

## Xcode / repo

- [x] `project.yml`: targets `Hallpass`, `HallpassNetd`, `HallpassAgent`
- [x] Swift package `HallpassCore`
- [x] `Config/Identity.xcconfig`: `HALLPASS_*` macros
- [x] App display name, icons, usage strings
- [x] `Extension/Resources/Info.plist`: `com.apple.networkextension.filter-data` in `NEProviderClasses`
- [x] Entitlements: network extension filter + DNS proxy
- [x] `tools/package.sh`, `tools/release.sh`, `mdm/*.in`
- [x] Jamf EA script and `--jamf` report `Hallpass`

## MDM artifacts

- [x] `hallpass.mobileconfig.in` (system extensions + DNS + web content filter)
- [x] `hallpass-bypass-controls.mobileconfig.in`
- [x] Two designated requirements in package build (`package.sh`)

## Docs split

- [x] Hallpass README and planning index
- [x] `docs/threat-model.md` extended for socket layer
- [x] Upstream SafeRoom references kept in LICENSE

## Git

- [x] Remote: `just-an-oldsalt/hallpass` (private)