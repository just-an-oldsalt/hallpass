# Productionization backlog

Compact plan from Phase 2 dev work: what ships to fleets, what polishes the macOS app, and what keeps **install / upgrade** off the reboot path. Implementation status is noted so this doc can replace scrolling the thread.

**Related:** [phase2-validation.md](../phase2-validation.md), [building.md](../building.md), [phase2-workshop-rules.md](phase2-workshop-rules.md).

---

## Already in the tree (ship with next release)

| Item | Notes |
|------|--------|
| **Phase 2 core** | `RulesURL` / SHA / sync, evaluator, cookbook `rules.json` live |
| **`tools/release.sh`** | No `xcodebuild -quiet` (Xcode 27); `profile_named` uses `return` not `exit` |
| **`SystemExtensionInstaller`** | In-place `.replace` only. Do not deactivate after replace: that revokes inherited user approval and can leave the extension waiting for user. |
| **`tools/install-dev.sh`** | Kill all Hallpass copies (incl. DerivedData), copy, `--activate`, open apps; reboot hint when sysext pending |
| **Status UI** | Orange note when **Debug** runs from **DerivedData** (use `/Applications`) |
| **Extension `main.swift`** | Control XPC listener before `startSystemExtensionMode` |
| **`--status` retries** | Longer XPC wait after extension churn |

**Release step:** `make release` (fleet) or `DEV_CONTROLS=1 make release && make install` (dev), bump **`CURRENT_PROJECT_VERSION`** whenever **`HallpassNetd`** changes.

---

## P0 — Fleet install & upgrade (no routine reboot)

**Goal:** MDM pkg or app auto-update replaces `/Applications/Hallpass.app`; postinstall `--activate`; protection stays or comes back from profile; **no** user reboot in the common case.

| # | Work | Detail |
|---|------|--------|
| 1 | **Exercise upgrade path on a clean Mac** | Install pkg build *N*, then pkg *N+1* (or Jamf `make package` twice). Confirm `--status` and Jamf EA without reboot. |
| 2 | **Postinstall uses installer** | Ensure `package.sh` postinstall calls the same `SystemExtensionInstaller` path as `--activate` (already shares `CommandLineActivator`). |
| 3 | **Preinstall discipline** | Preinstall already quits GUI/agent; document: do not leave Xcode **Debug** Hallpass running during fleet deploy. |
| 4 | **Operational doc** | One paragraph for admins: rare **“activates after reboot”** from `--activate`; do not use `systemextensionsctl uninstall` on SIP-on Macs; `gc` does not clear **waiting to uninstall on reboot**. → in [building.md](../building.md) (started) + [mdm.md](../mdm.md) “Upgrading”. |
| 5 | **Version bump policy** | Any change under `Extension/` or embedded sysext → increment `CURRENT_PROJECT_VERSION` in `project.yml` before release. |

**Success:** Two consecutive production installs on a test Mac; `systemextensionsctl list` shows one `netd` row; `--status` JSON immediate.

---

## P1 — App UI & status (visual refinements)

**Goal:** Window reflects Phase 2 and common failure modes without reading CLI JSON.

| # | Work | Detail |
|---|------|--------|
| 1 | **Rules in the window** | When `rulesFeed` present, show rule count, last sync result, sha prefix (mirror list section). |
| 2 | **Protection / System sections** | Clear copy when extension is up but DNS proxy off vs XPC dead (today both can feel like “Not running”). |
| 3 | **Post-upgrade banner** | Short-lived “Refreshing system extension…” while `SystemExtensionInstaller` remediates (surface `ExtensionActivator.state`). |
| 4 | **Dev vs fleet** | Fleet build: no Development section; dev build: keep TestPolicy docs link in footer or `docs/building.md`. |
| 5 | **Agent parity** | Menu bar agent health string when rules sync fails (optional; agent already polls status). |
| 6 | **Polish pass** | App icon/category warning in Xcode; deprecate `filterBrowsers` if noise; trim deprecated-warning-only diffs. |

**Non-goals:** Consumer rule editor, Workshop tenant UI.

---

## P1 — Cookbook & validation fixtures

**Goal:** Public smoke tests match live list + DNS reality ([phase2-validation.md](../phase2-validation.md) rows 2–3).

| # | Work | Detail |
|---|------|--------|
| 1 | **TEST-NET alignment** | Fixture allow uses `198.51.100.0/24`; cookbook list today blocks other `198.51.*` — add `198.51.100.0/24` to a cookbook test line **or** change fixture to a CIDR already on the list (e.g. `198.51.161.0/24`). |
| 2 | **DNS smoke zone** | Done: `api.rules-test.oldsalt.zone` (+ harness hosts) in Cloudflare; see `tools/harness/sweep.sh`. |
| 3 | **Close validation matrix** | Rows 4–6: monitor+rules, bad rules hash, no-`RulesURL` regression. |
| 4 | **Optional CLI** | `--enable-rules-cookbook` or document TestPolicy-only (no duplicate `--enable-cookbook` overwriting policy). |

---

## P2 — Release engineering & repo hygiene

| # | Work | Detail |
|---|------|--------|
| 1 | **Sync [roadmap.md](roadmap.md)** | Phase 2 header → implemented; link this doc. |
| 2 | **Commit backlog** | `release.sh`, `install-dev.sh`, `SystemExtensionInstaller`, `project.yml` build 28+, `StatusView`, `main.swift`, `building.md`, `phase2-validation.md`. |
| 3 | **Cookbook repo** | iCloud deadlock on `~/Documents/GIT/cookbook` — keep R2 publish path documented (wrangler or API); optional `rules.json` in `build/cli.ts --publish`. |
| 4 | **CI** | `make test` on PR; optional release job manual. |
| 5 | **Package guard** | `package.sh` already refuses `DEV_CONTROLS` builds — keep fleet releases `DEV_CONTROLS=0`. |

---

## P2 — Documented gaps (not blocking production DNS+list+sockets)

| Gap | Stance |
|-----|--------|
| **CDHash on live flows** | Parsed in model; enforcement when OS exposes hash on filter flows — document in [phase2-workshop-rules.md](phase2-workshop-rules.md). |
| **DNS `rulesFeed` in monitor telemetry** | Partial; flesh out in status JSON docs if fleets need it. |
| **IPv6 / default-deny sockets** | Phase 3+ per roadmap. |

---

## Suggested order of execution

```mermaid
flowchart LR
  A[Commit + release 0.1.11] --> B[Pkg upgrade test Mac]
  B --> C[UI rulesFeed section]
  C --> D[Cookbook fixture alignment]
  D --> E[Finish phase2-validation matrix]
```

1. Land code above + bump build → one dev `make update` smoke.  
2. Two-version pkg test without reboot.  
3. UI rules panel + validation fixtures.  
4. Roadmap/README pointer to this file.

---

## Conversation compaction (one paragraph)

Phase **2 rules** work on `main`; **cookbook** hosts `rules.json`. Dev pain came from **Xcode Debug vs `/Applications`**, **`xcodebuild -quiet`**, **`profile_named` exit**, and **sysext 27→28** leaving reboot-pending state — addressed in scripts + **`SystemExtensionInstaller`**, with **reboot** only as OS cleanup when already stuck. Post-reboot **TestPolicy** + cookbook → **`rulesFeed` PASS**; socket block works; DNS fixture zone needs real records. **Production** = pkg upgrade + activate + remediation, UI surfacing rules, cookbook/list alignment, finish validation doc.