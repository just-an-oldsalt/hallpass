# Phase 2: Workshop rule sync and app controls

## Objective

Move from **global CIDR deny** to **Santa/Workshop-compatible** policy: team ID, signing ID, remote matchers, precedence, and explicit allows.

Reference: [Workshop network rules](https://northpole.security/docs/workshop/rules/network-rules).

## Product decisions (locked for implementation)

| Topic | Decision |
|-------|----------|
| Socket posture | **Targeted blocks only** — no fleet-wide socket whitelist / default-deny egress. Unmatched outbound flows **allow**. DNS `PermitOnly` from SafeRoom remains a **name** policy, not a socket lockdown. |
| Rules format | **JSON document** via `RulesURL` (not line-oriented like `list.txt`). See `tools/fixtures/cookbook-rules.json`. |
| Process precedence | On-host tie-break uses Workshop order, including **CDHash → signing ID → team ID → any-process** for the key that matched. CDHash rules are **parsed** in v2; they enforce only when the filter API supplies a hash (likely later); until then CDHash-only rules simply never match. |
| Monitor mode | **Never block** — winning `deny` / `silent_deny` still **allows** the flow or lookup; counters and logs record **would-block** (and audit rules still log). Agent treats silent vs deny per action class when not in monitor. |
| Polish / ceremony | After Phase 2 functionality (validation doc, cookbook upload OK during dev). |
| Public test feed | Host `rules.json` + `.sha256` on **cookbook.oldsalt.zone** beside `list.txt` — see [tools/fixtures/README-rules.md](../../tools/fixtures/README-rules.md). |

## Sync model (SafeRoom-like)

Mirror list sync:

| Key | Role |
|-----|------|
| `RulesURL` | HTTPS JSON document |
| `RulesSHA256URL` | Integrity |
| `RulesAuth` | Bearer or mTLS (reuse `Auth` patterns) |
| `RulesRefreshSeconds` | Minimum 300 s, same discipline as list |

Store last-good rules on disk in `/Library/Application Support/Hallpass/rules.json` (name TBD). Status JSON adds `rules: { state, count, sha256Prefix, ignoredKeys }`.

**Feed compilation:** `list.txt` still produces **generated rules** (tag `feed:threat`, low rank, silent deny). MDM JSON merges in the same store.

## Compatibility stance

**Goal:** Import a **subset** of Workshop connection + DNS rules without a Workshop subscription.

Document supported fields explicitly. Unsupported fields → `ignored` array in status (same pattern as `ProviderPolicy.ignored`).

### Minimum viable subset (enterprise)

**Connection rules**

- `name`, `action` (`allow` | `deny` | `silent_deny` | `audit`)
- `rank` / `priority` (one of)
- `direction` (`outgoing` default for egress focus)
- `process_team_ids[]`
- `process_signing_ids[]` (with `TEAMID:identifier` form)
- `remote_addresses[]` (CIDR + host)
- `remote_domains[]`, `remote_hostnames[]` (where OS exposes hostname on flow)
- `ports[]`, `protocols[]`

**DNS rules**

- `name`, `action`, `rank`
- Name/domain matchers aligned with Workshop DNS rule kind

**Defaults (MDM)**

- **Sockets:** implicit **allow** when no connection rule matches (no `network_flow_default_action` deny in Hallpass fleets).
- **DNS:** no Workshop-style default deny; unmatched lookups follow existing list / permit-only / compiled feed rules (unchanged from SafeRoom semantics).

**Defer:** CDHash **matching** on live flows until the API provides it; incoming direction; ICMP; full Santa on-host tie-break test suite beyond documented subset.

## Evaluator

Single `RuleEvaluator` module:

1. Collect matching rules for event (flow or DNS query).
2. Sort by Workshop precedence (priority/rank → **CDHash > signing ID > team ID > any-process** → remote tier → … → action class → rule id).
3. Return winning action.

When `policy.monitorOnly` is true, remap enforce outcomes: **allow** the event but emit **would-block** telemetry (DNS and sockets).

Both `NEDNSProxyProvider` and `NEFilterDataProvider` call into evaluator. DNS-specific kinds skip socket provider; connection kinds skip DNS provider.

## Filter control provider

Apple’s content-filter design expects a **control provider** to write rule data for the data provider to read.

Options:

| Option | Pros | Cons |
|--------|------|------|
| App-hosted `NEFilterControlProvider` | Apple-documented | Second extension target in app |
| Data provider reads shared file only | Simple | Large rule updates must be atomic (write temp + rename) |
| Hybrid | Control pushes on MDM/rules sync | More moving parts |

**Recommendation:** shared atomic file in phase 2.0; add control provider if Apple-required APIs demand it (confirm during spike).

## Application-level allows (why phase 2)

Phase 1 cannot express:

- “Only `TEAMID:com.corp.vpn` may talk to `10.0.0.0/8`” while the threat feed blocks that range for everyone else
- “Deny payroll malware signing ID to `payroll.vendor.com`” while other apps may still reach it

Those need signing ID / team ID (or CDHash) matchers + **targeted** allow/deny rules with higher precedence than feed denies.

**Signing ID format:** match SafeRoom logs and Workshop (`346JJCHZP7:com.example.app`).

**Team ID only:** broader, easier MDM authoring; weaker security (any binary from team).

## Santa binary / CDHash

Workshop supports CDHash process keys. Hallpass **parses** `process_cd_hashes[]` and applies **CDHash-first** precedence when a flow supplies a hash. Without filter/API support, CDHash-only rules do not match (status may list them as inert). ES correlation remains out of scope.

## Workshop / Santa integration reality

Public Santa repo includes **stubs** and XPC to a **private** network extension ([PR #741](https://github.com/northpolesec/santa/pull/741)). Hallpass implements its own extension; rule **files** can align, not necessarily the same Mach/XPC protocol.

Fleets running Santa + Hallpass simultaneously would be unusual (overlap). If both needed, treat as separate products with documented conflict (like SafeRoom vs Hallpass DNS).

## Spike 0 (before large diffs)

Confirm `NEFilterSocketFlow` exposes signing ID (and any CDHash) on the Macs you care about. DNS proxy already has signing ID on app-proxy flows; per-app **socket** allows need this.

## Testing (phase 2 exit)

| Scenario | Expected winner |
|----------|-----------------|
| Feed deny CIDR + rules allow signing ID to same IP | Allow |
| Monitor on + winning deny | Flow allowed; would-block logged |
| Two rules same rank, one domain one CIDR for same destination | Per Workshop remote tier |
| DNS deny domain + DNS allow hostname | Allow hostname |
| DNS event vs socket event | Independent evaluators (kinds never compete) |
| Malformed rule file | Keep last good; `DEGRADED` |
| Cookbook `rules.json` + `list.txt` over HTTPS | Sync without local edits |

Full matrix: `docs/phase2-validation.md` (to be added with implementation).