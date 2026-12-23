# Roadmap

> **Phase 0 and Phase 1 are complete in the product.** See [phase1-validation.md](../phase1-validation.md) for sign-off tests. Phase 2 is **implemented** — finish on-device validation and production polish per [productionization.md](productionization.md).

## Phase 0 — Rename and extension shell — **complete**

Goal: **Hallpass** identity in Xcode, MDM templates, and logs; one system extension target with two provider types; CI green.

- [x] `com.oldsalt.hallpass` app + `com.oldsalt.hallpass.netd` system extension
- [x] MDM: system extensions allowlist, DNS proxy, **web content filter**
- [x] `NEFilterDataProvider` loads and passes or drops flows per list
- [x] Status/`--jamf` reports list health and socket counters when the proxy is running

**Exit:** MDM can install app + profiles; extensions load; enforcement is Phase 1.

---

## Phase 1 — List-driven IPv4 socket enforcement — **complete**

Goal: **Same threat list as SafeRoom** additionally blocks **outbound TCP/UDP to listed IPv4 CIDRs**, all processes equally.

### Delivered

- Compile `list.txt` address lines → in-memory IPv4 trie (`AddressRanges<UInt32>`)
- `NEFilterSocketFlow` → drop (or allow + count in monitor mode)
- Outbound only for v1
- MDM list URL/path/SHA256/auth/refresh/monitor-only mirrored from DNS extension
- Block events and local alerts (IP on socket path; signing ID when DNS path provides it)
- Fail-open on extension crash / empty list (match SafeRoom ops stance)
- Menu-bar agent, CLI `--enable-*`, dual-app release packaging

### Exit criteria (see validation doc)

1. `curl` / `nc` to a **listed IPv4** succeeds with Hallpass off, fails with Hallpass on (enforce mode), **without DNS**.
2. DNS blocking for listed domains still matches SafeRoom behavior.
3. Jamf/status shows list health **and** socket counters.
4. VPN reconnect test documented in [phase1-validation.md](../phase1-validation.md).

---

## Phase 2 — Workshop rule sync and application controls — **implemented (validate + productionize)**

Polish, install/upgrade, UI, and cookbook fixtures: **[productionization.md](productionization.md)**.

Goal: **Allow/deny by signing ID and team ID** and remote matchers; rules synced like lists.

### In scope

- `RulesURL` + SHA256 + auth + refresh (parallel to list sync)
- On-host rule store + evaluator aligned with [Workshop network rules](https://northpole.security/docs/workshop/rules/network-rules) (**documented subset**)
- Process matchers: **Team ID**, **signing ID** (`TEAMID:bundle.id`)
- Connection matchers: CIDR, domain, hostname; ports; protocol; direction
- DNS rule kind merged with existing `DNSFilter` (or single evaluator feeding both providers)
- Compiled feed rules: low rank, silent deny from `list.txt`
- Sockets: default **allow** when no rule matches (targeted blocks only; no fleet socket whitelist mode)
- `NEFilterControlProvider` (or app-pushed filter rules on disk) for atomic rule updates

### Out of scope

- Full Workshop tenant API / tag management UI
- CDHash rules unless ES correlation is scoped
- Consumer prompts

### Exit criteria

1. Rules-delivered allow: `TEAMID:com.corp.app` → listed CIDR overrides feed deny for that app only (see cookbook `rules.json` fixture).
2. Import sample Workshop JSON fragment without manual editing (subset documented).
3. Precedence matches Workshop doc for the implemented fields (spot-check cases in tests).

---

## Phase 3+ (optional, not committed)

- IPv6 socket enforcement
- `FilterPackets` / ICMP
- Cookbook publishes companion `rules-feed.json`
- Resolver/IP bypass packs (DoH provider CIDRs) as static rule packs