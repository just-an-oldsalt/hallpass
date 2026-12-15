# Phase 2: Workshop rule sync and app controls

## Objective

Move from **global CIDR deny** to **Santa/Workshop-compatible** policy: team ID, signing ID, remote matchers, precedence, and explicit allows.

Reference: [Workshop network rules](https://northpole.security/docs/workshop/rules/network-rules).

## Sync model (SafeRoom-like)

Mirror list sync:

| Key | Role |
|-----|------|
| `RulesURL` | HTTPS JSON document |
| `RulesSHA256URL` | Integrity |
| `RulesAuth` | Bearer or mTLS (reuse `Auth` patterns) |
| `RulesRefreshSeconds` | Minimum 300 s, same discipline as list |

Store last-good rules on disk in `/Library/Application Support/HallPass/rules.json` (name TBD). Status JSON adds `rules: { state, count, sha256Prefix, ignoredKeys }`.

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

- `network_flow_default_action`
- `dns_default_action` (or map permit-only to compiled rules)

**Defer:** CDHash process keys, incoming direction, ICMP, full Santa on-host tie-break test suite.

## Evaluator

Single `RuleEvaluator` module:

1. Collect matching rules for event (flow or DNS query).
2. Sort by Workshop precedence (priority/rank → process specificity → remote tier → …).
3. Return winning action.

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

- “Only `TEAMID:com.corp.vpn` may talk to `10.0.0.0/8`”
- “Deny all except payroll app to `payroll.vendor.com`”

Those need signing ID / team ID matchers + allow rules with higher rank than feed denies.

**Signing ID format:** match SafeRoom logs and Workshop (`346JJCHZP7:com.example.app`).

**Team ID only:** broader, easier MDM authoring; weaker security (any binary from team).

## Santa binary / CDHash

Workshop supports CDHash process keys. Implementation options:

1. **Defer** — enterprise uses team/signing ID only.
2. **Correlate with ES** — far out of scope unless Hall Pass also ships execution control.

Do not promise CDHash in phase 2 without ES.

## Workshop / Santa integration reality

Public Santa repo includes **stubs** and XPC to a **private** network extension ([PR #741](https://github.com/northpolesec/santa/pull/741)). Hall Pass implements its own extension; rule **files** can align, not necessarily the same Mach/XPC protocol.

Fleets running Santa + Hall Pass simultaneously would be unusual (overlap). If both needed, treat as separate products with documented conflict (like SafeRoom vs Hall Pass DNS).

## Testing (phase 2 exit)

| Scenario | Expected winner |
|----------|-----------------|
| Feed deny CIDR + MDM allow signing ID to same IP | Allow |
| Two rules same rank, one domain one CIDR for same destination | Per Workshop remote tier |
| DNS deny domain + connection allow team ID | Clarify per-kind evaluation (DNS event vs socket) |
| Malformed rule file | Keep last good; `DEGRADED` |