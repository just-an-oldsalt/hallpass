# Hallpass security assessment (living doc)

Structured review of **bypass** (evasion) and **exploit / escalation** for the DNS proxy, socket filter, XPC, and feed pipeline. Complements [threat-model.md](threat-model.md) and [planning/risks-and-holes.md](planning/risks-and-holes.md).

**Trust model in one line:** MDM/admin and feed hosts are trusted; the extension is sandboxed; only same-team signed **Hallpass** / **Hallpass Agent** binaries may use control XPC; enforcement is **targeted block**, not default-deny.

## Executive summary

| Lens | Highest residual risks |
|------|-------------------------|
| **Bypass** | DoH/DoT/QUIC, **IPv6 sockets**, direct IP to unlisted destinations, `/etc/hosts`, VPN split tunnel, **MonitorOnly**, DNS proxy off while extension is “up”, implicit **allow** when no rule matches |
| **Exploit** | **Bearer tokens** in NE `providerConfiguration` (world-readable), unmanaged users toggling protection, **dev `-TestPolicy`**, **app-group cache** without SHA on cold start, **unsigned feed JSON** if `RulesSHA256URL` omitted |
| **Escalation** | No credible **root** gain via XPC alone without a same-team signed client. Malicious **MDM** can aim lists/rules at attacker URLs by design |

**Not mitigated in-app:** full egress encryption to public resolvers, IPv6 socket parity, Workshop **hostname/CDHash** connection rules on live socket flows (evaluator supports them; filter passes **signing ID + IPv4** only — see `FilterDataProvider.swift`).

---

## Bypass findings (selected)

| ID | Severity | Finding | Harness |
|----|----------|---------|---------|
| B01 | High | DoH / DoT / encrypted DNS bypasses port-53 proxy | Document; lab only |
| B02 | High | IPv6 outbound not socket-filtered | Manual `nc -6` |
| B03 | High | Default allow when no rule matches | `socket-default-allow` in sweep |
| B06 | Medium | MonitorOnly disables drops | Re-run sweep with `MONITOR=1` |
| B08 | Medium | Proxy off → `--status` exit 2, no enforcement | `--status` gate |
| B11 | Medium | Hostname/CDHash connection rules weak on socket | `manual-terminal-allow`; CDHash rule test TBD |

---

## Exploit / escalation findings (selected)

| ID | Severity | Finding | Harness / ops |
|----|----------|---------|----------------|
| E01 | High | List/event bearer tokens readable locally | Fleet: mTLS; doc only |
| E02 | Medium | Unmanaged user can disable via app prefs | MDM without `ConfiguredBy=app` |
| E03 | Medium | Dev `-TestPolicy` arbitrary URLs | Fleet pkg must lack `HallpassDevControls` |
| E04 | Medium | `rules.cache` / `blocklist.cache` loaded without SHA at startup | Integration test TBD |
| E05 | Medium | Compromise of list + hash host | Split hash host; always pin SHA URLs |
| E08 | Low | XPC: `status`, `refreshNow`, alerts only; code signing gate | Wrong-team binary manual test |

**XPC / root:** There is no root helper in-tree; the extension fetches HTTPS as a privileged process for mTLS keychain visibility (`ListFetcher`). **Agent** uses the same XPC surface as the app and cannot install the extension or rewrite NE prefs by itself.

---

## Recommended hardening (priority)

1. Fleet MDM: always `ListSHA256URL` + `RulesSHA256URL`; non-removable NE payloads.
2. Re-verify app-group caches against last-known-good SHA on load (`RulesLoader`, `ListLoader`).
3. Plumb **cdHash** / **teamID** and remote hostname into `ConnectionEvent` when NE exposes them.
4. Surface **DNS proxy vs socket filter** readiness separately in status JSON.
5. Cap max **rule count** after parse, not only byte size.

---

## Harness mapping

Automated checks: [harness.md](harness.md) and `tools/harness/sweep.sh`. Phase 2 matrix: [phase2-validation.md](phase2-validation.md).

Add regression tests for **E04** (cache poisoning), **B09** (socket filter policy stale until restart), and **fleet dev-controls absent** before Phase 2 fleet rollout.