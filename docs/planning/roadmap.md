# Roadmap

## Phase 0 — Rename and extension shell (no policy logic)

Goal: **Hall Pass** identity in Xcode, MDM templates, and logs; one system extension target prepared for two provider types; CI still green.

- [ ] `com.oldsalt.hallpass` app + `com.oldsalt.hallpass.netd` system extension (names TBD in [rename-from-saferoom.md](rename-from-saferoom.md))
- [ ] Duplicate/adapt MDM: system extensions allowlist, DNS proxy, **web content filter**
- [ ] `NEFilterDataProvider` stub that passes all flows (proves MDM + load path)
- [ ] Status/`--jamf` reports filter loaded vs DNS only

**Exit:** MDM can install app + profiles; extensions load; no enforcement.

---

## Phase 1 — List-driven IPv4 socket enforcement

Goal: **Same threat list as SafeRoom** additionally blocks **outbound TCP/UDP to listed IPv4 CIDRs**, all processes equally. Prove “works or doesn’t” without Workshop JSON.

### In scope

- Compile `list.txt` address lines → in-memory IPv4 trie (reuse `AddressRanges<UInt32>`)
- On each new `NEFilterSocketFlow`, if remote IPv4 ∈ deny set → **drop** (or `NEFilterActionDrop` equivalent)
- **Outbound** only for v1
- MDM list URL/path/SHA256/auth/refresh/monitor-only mirrored from DNS extension
- Block events: remote IP, ports, proto, signing ID when OS provides it
- Fail-open on extension crash / empty list (match SafeRoom ops stance unless explicitly overridden for socket path)

### Out of scope

- Workshop `RulesURL` and precedence engine
- Team ID / signing ID **policy** (log signing ID only if available)
- IPv6 socket enforcement (document as follow-up immediately after IPv4 stable)
- ICMP / `FilterPackets = true`
- Domain/hostname on connect (no DNS correlation engine yet)
- Consumer app mode / `ConfiguredBy = app` (enterprise-only simplifies phase 1; optional later)

### Exit criteria

1. `curl` / `nc` to a **listed IPv4** succeeds with Hall Pass off, fails with Hall Pass on, **without DNS**.
2. DNS blocking for listed domains still matches SafeRoom behavior.
3. Jamf/status shows list health **and** filter health.
4. VPN reconnect test documented (pass/fail with remediation).

---

## Phase 2 — Workshop rule sync and application controls

Goal: **Allow/deny by signing ID and team ID** and remote matchers; rules synced like lists.

### In scope

- `RulesURL` + SHA256 + auth + refresh (parallel to list sync)
- On-host rule store + evaluator aligned with [Workshop network rules](https://northpole.security/docs/workshop/rules/network-rules) (**documented subset**)
- Process matchers: **Team ID**, **signing ID** (`TEAMID:bundle.id`)
- Connection matchers: CIDR, domain, hostname; ports; protocol; direction
- DNS rule kind merged with existing `DNSFilter` (or single evaluator feeding both providers)
- Compiled feed rules: low rank, silent deny from `list.txt`
- MDM: `NetworkFlowDefaultAction`, optional inline `VendorConfig` for defaults
- `NEFilterControlProvider` (or app-pushed filter rules on disk) for atomic rule updates

### Out of scope

- Full Workshop tenant API / tag management UI
- CDHash rules unless ES correlation is scoped
- Consumer prompts

### Exit criteria

1. MDM-delivered rule: “allow `TEAMID:com.corp.app` → `corp.example.com`” overrides feed deny for that app.
2. Import sample Workshop JSON fragment without manual editing (subset documented).
3. Precedence matches Workshop doc for the implemented fields (spot-check cases in tests).

---

## Phase 3+ (optional, not committed)

- IPv6 socket enforcement
- `FilterPackets` / ICMP
- Cookbook publishes companion `rules-feed.json`
- Resolver/IP bypass packs (DoH provider CIDRs) as static rule packs