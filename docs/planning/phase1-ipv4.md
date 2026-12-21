# Phase 1: IPv4 socket enforcement

## Objective

Prove **outbound TCP/UDP** to **listed IPv4 prefixes** is blocked for **all processes**, independent of DNS, using the **existing list sync pipeline**.

## Control plane

Reuse SafeRoom’s:

- `ListURL` / `ListPath` / `ListSHA256URL` / `auth` / `refreshInterval`
- `BlocklistStore` compile path
- Health: `OK` / `DEGRADED` / `STALE` / `NO LIST`
- `MonitorOnly` → log would-block, do not drop

Policy reaches the filter extension via the same mechanisms as DNS (exact transport TBD in phase 0 spike):

1. **Preferred:** Duplicate policy keys into web content filter `VendorConfig` (MDM one profile, two payloads).
2. **Fallback:** App writes `policy.plist` + `blocklist.compiled` to `/Library/Application Support/Hallpass/`; both providers watch the same files.

## Data plane

### Provider

Subclass `NEFilterDataProvider`:

- Implement `handleNewFlow(_:)` (and verify UDP/socket flow API for your macOS 15+ deployment target).
- Read `remoteEndpoint` as `NWEndpoint` / `sockaddr` → extract IPv4.
- Lookup in `AddressRanges<UInt32>` built from list.
- Match → return drop; no match → allow.
- **Scope:** outbound flows only (ignore or pass inbound in v1).

Set `FilterPackets = false` in MDM. No raw IP fragments in userspace for phase 1.

### IPv4-only

- Ignore IPv6 endpoints in phase 1 (allow or log “not enforced”).
- Document cookbook hosts with only AAAA records: DNS path may block name; socket may still connect over IPv6. **Known hole** until IPv6 phase.

### Signing identifier

Phase 1 does not branch on process identity. DNS block events and alerts can include the querying app's signing ID when the DNS proxy provides it.

**Spike result (macOS 15+, Hallpass netd):** `NEFilterSocketFlow` in this deployment does **not** expose a stable `sourceAppSigningIdentifier`. Socket local alerts record **remote IP only** (`FilterDataProvider` passes `app: nil`). Per-app socket rules remain **phase 2**.

## Ordering relative to DNS

Recommended **policy** order for a connection to malicious IP:

1. App resolves name → DNS proxy may return NXDOMAIN (domain list).
2. App connects by IP → filter blocks CIDR list.

If app caches an old IP, socket rule still blocks. If app uses IPv6 only, phase 1 hole applies.

**Do not** assume DNS “learned” cache affects sockets.

## Performance

SafeRoom list lookup: ~140 ns for domains ([performance.md](../performance.md)). Socket path runs per **flow creation** (far fewer events than packets). IPv4 trie lookup should be negligible vs OS filter overhead.

Risk: **burst of short-lived connections** (telemetry) → CPU in extension. Mitigate with bloom/trie already used; profile with `make bench` extended for CIDR-only sets.

## Fail-open vs fail-closed

SafeRoom DNS **fails open** ([threat-model.md](../threat-model.md)). For phase 1 sockets:

| Event | Suggested behavior | Rationale |
|-------|-------------------|-----------|
| No list loaded | Allow | Match DNS; ops detect `NO LIST` |
| List load error | Last good list | Match DNS |
| Cannot parse remote endpoint | Allow + log | Avoid bricking laptop |
| Extension crash | macOS restarts extension; brief window | Document |

**Permit-only DNS** does not automatically imply permit-only sockets in phase 1. If fleet needs lockdown egress, that is **phase 2** (`NetworkFlowDefaultAction` + rules). Calling this out avoids scope creep.

## Implementation spikes (ordered)

1. **Empty filter** loads via MDM on clean VM; `systemextensionsctl list` shows netd.
2. **Deny all outbound TCP to one test /32** hardcoded → confirm `nc` fails.
3. **Wire compiled list** from shared store; one cookbook CIDR.
4. **Monitor-only** emits unified log lines without drop.
5. **VPN on/off** while filter active (copy SafeRoom 0.1.3 path-change discipline).
6. **Extension update** with cached list (SafeRoom package update story).

## Testing matrix (exit criteria)

| Case | Expected |
|------|----------|
| TCP connect to listed IPv4 | Fail when enforcement on |
| TCP connect to same IP, DNS off / `/etc/hosts` | Still fail |
| TCP to non-listed IP | Success |
| UDP to listed IP (e.g. `nc -u`) | Fail if UDP flows appear in provider |
| Listed domain, unlisted IP | DNS blocks; socket irrelevant |
| Unlisted domain, listed IP in A record | DNS may NXDOMAIN; if connect-by-IP, socket blocks |
| MonitorOnly | Connect succeeds; log shows would-block |
| IPv6 connect | **Not blocked in phase 1** (documented) |