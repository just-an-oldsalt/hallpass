# Architecture

## High-level data plane

```mermaid
flowchart LR
  subgraph apps [Processes]
    A[Any app]
  end
  subgraph os [macOS]
    R[Resolver / sockets]
  end
  subgraph oldpass [Hall Pass system extension netd]
    DNS[NEDNSProxyProvider]
    FIL[NEFilterDataProvider]
    ENG[Shared policy + lists + rules]
  end
  subgraph upstream [Network]
    U[DNS resolvers]
    I[Internet]
  end

  A --> R
  R -->|UDP/TCP 53| DNS
  DNS --> ENG
  DNS --> U
  R -->|new socket flows| FIL
  FIL --> ENG
  FIL -->|allow| I
  FIL -->|deny| X[drop]
```

DNS and socket paths **share** compiled threat data in phase 1. Phase 2 adds a merged **rule store** (feed-generated + MDM JSON).

## Why Santa’s shape (confirmation)

North Pole Security’s network feature uses:

| MDM payload | Extension point | Purpose |
|-------------|-----------------|---------|
| `com.apple.dnsProxy.managed` | `NEDNSProxyProvider` | DNS sinkhole / policy |
| `com.apple.webcontent-filter` (`FilterSockets`) | `NEFilterDataProvider` | TCP/UDP flow verdicts |

Same provider bundle ID for both (`com.northpolesec.santa.netd` in their docs). Hall Pass should mirror this: **one signed system extension**, two provider classes in `NEProviderClasses` (exact plist layout to verify in phase 0 spike).

SafeRoom today: **only** the DNS row, separate `*.dnsproxy` bundle. Hall Pass migration merges into `*.netd` or keeps DNS proxy bundle and adds second extension (worse UX: two approvals, two non-removable IDs). **Recommendation: single netd.**

### Content filter vs transparent proxy

| Approach | MDM | Pros | Cons |
|----------|-----|------|------|
| **NEFilterDataProvider** | `com.apple.webcontent-filter` | Santa/EDR precedent; flow metadata; no fake VPN UI | Requires filter control path; filter install resets connections |
| **NETransparentProxyProvider** | `com.apple.vpn.managed` `TransparentProxy` | Full app-proxy relay | Must handle every flow; more latency; different ops story |

Phase 1 needs **verdict only** (block listed IPs), not relay. **Content filter fits.**

Apple documents transparent proxy improvements for “connect by name” flows ([`NETransparentProxyProvider`](https://developer.apple.com/documentation/networkextension/netransparentproxyprovider)); that matters more if you terminate and re-open connections. Hall Pass phase 1 does not need it.

## Shared core (SafeRoom carryover)

Keep `SafeRoomCore` (rename to `HallPassCore` in phase 0) as the shared library:

| Module | Phase 1 | Phase 2 |
|--------|---------|---------|
| `ListUpdate` / `ListParser` / `CompiledList` | List sync | Same |
| `AddressRanges` / `CIDRRule` | Socket IPv4 deny | Connection rule CIDR |
| `DNSFilter` / `BlocklistStore` | DNS path | DNS rule kind |
| `ProviderPolicy` | Extend keys | `RulesURL`, defaults |
| `BlockEvent` / `EventPoster` | Add flow fields | Rule `name` attribution |
| `ExtensionStatus` | Filter health | Rule sync health |

## Policy distribution

**Phase 1 (enterprise):** MDM-only, same as locked SafeRoom fleets:

- DNS: `ProviderConfiguration` in DNS proxy payload → `VendorData` at `startProxy` (SafeRoom pattern).
- Filter: `VendorConfig` dictionary in web content filter payload (standard Apple pattern) **or** shared file in `/Library/Application Support/HallPass/` written by app at install time from DNS payload (spike: which channel is readable at filter start).

**Phase 2:** Add HTTPS `RulesURL` synced into a file the data provider reads; `NEFilterControlProvider` updates rule store on change (Apple’s intended pattern for large rule sets).

App responsibilities:

- Install/activate filter configuration (`NEFilterManager`)
- Register system extension(s)
- XPC status for CLI/`--jamf`
- Optional: host `NEFilterControlProvider` in app extension target (separate from system extension) per Apple’s content-filter architecture

## List → enforcement (phase 1)

Address lines in `list.txt` already parse to `CIDRRule` and `AddressRanges` ([list-format.md](../list-format.md)). Today they affect **DNS answers only**.

Phase 1 addition:

```
foreach line in compiled.v4:
  if action == deny (implicit for threat feed):
    socketDenySet.insert(range)
```

Domain lines **do not** affect sockets in phase 1 (avoids half-baked SNI/hostname matching). Threat model doc should state: **phase 1 IP enforcement = CIDR lines only.**

Monitor-only: DNS already has `MonitorOnly`; socket path should **audit log without drop** for parity.

## Coexistence with SafeRoom

**Do not install both products** on one Mac. Two DNS proxy providers fight for the same slot. Hall Pass supersedes SafeRoom for fleets that need sockets.

Developers: uninstall SafeRoom profiles/extensions before testing Hall Pass.

## MDM profile bundle (target)

1. `com.apple.systemextensions.managed` — allow + non-removable `com.oldsalt.hallpass.netd`
2. `com.apple.dnsProxy.managed` — policy + `ProviderDesignatedRequirement`
3. `com.apple.webcontent-filter` — plugin filter, designated requirement, `FilterSockets=true`, `FilterPackets=false`
4. Optional: existing `saferoom-bypass-controls` successor for browser DoH (still relevant for **name** bypass; socket rules partially close DoH **connector** IPs in later rule packs)

Deploy order: profiles before or with package (SafeRoom [mdm.md](../mdm.md) notes apply).

## Technical confirmation summary

| Requirement | Verdict |
|-------------|---------|
| MDM silent approval for socket filter | **Yes**, with `FilterDataProviderDesignatedRequirement` + system extension profile (same class of problem SafeRoom already solves for DNS) |
| Block outbound TCP/UDP to CIDR without DNS | **Yes**, via `NEFilterDataProvider` |
| Per-app rules in phase 1 | **No** (not required); metadata may be logged |
| Per-app rules phase 2 | **Yes**, signing ID / team ID on `NEFilterFlow` (confirm in spike) |
| Workshop JSON import | **Feasible** as phase 2; not byte-identical to Santa without their private extension |
| Same cookbook list for DNS + IP | **Yes** for CIDR lines; domain lines DNS-only until phase 2+ |