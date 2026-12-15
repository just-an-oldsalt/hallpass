# Risks, holes, and unknowns

Poking holes in the plan on purpose. Each item should become a test, doc note, or phase gate.

## Architecture and platform

### One extension vs two

**Risk:** Xcode or notarization may reject two `NEProviderClasses` in one system extension, or only one activates.

**Mitigation:** Phase 0 spike clone Santa plist pattern; if blocked, fall back to two extensions (higher MDM burden).

### Only one content filter

**Risk:** macOS may allow only one socket filter provider. Conflicts with other EDR (CrowdStrike, SentinelOne, etc.).

**Mitigation:** Document **incompatibility** or **filter chain** reality; fleet checklist “disable other socket filters.” No technical merge with third-party filters.

### Filter activation tears down connections

**Santa documents** network extension install resets connections ([network extension](https://northpole.security/docs/santa/deployment/network-extension)).

**Mitigation:** Install on reboot/wake policy; communicate change windows; same as Santa ops.

### DNS proxy + filter on same Mac

**Risk:** Misconfigured profiles enable DNS without filter (partial protection).

**Mitigation:** Single MDM template always ships both payloads; status reports **partial** if one provider down.

## Bypass and threat model

### IPv6 (phase 1)

**Hole:** Malware or app connects via **AAAA** only; CIDR v4 list silent.

**Mitigation:** Phase 1 explicit non-goal; threat-model callout; phase 1.5 IPv6 socket trie.

### Direct IP / no DNS

**Addressed in phase 1** for IPv4 CIDR lines. Domain lines still DNS-only.

### DNS over HTTPS / QUIC / DoT

**Hole:** Name never hits port 53; user connects to resolver IP on 443/853.

**Mitigation:** Partially closed in phase 1 if cookbook adds **resolver CIDRs** as address lines (static pack). Full fix needs phase 2 rules or always-on block list for known DoH endpoints. Keep bypass-controls profile for browsers.

### `/etc/hosts`, local resolver cache

Unchanged from SafeRoom: hosts file bypasses DNS proxy; socket phase 1 still blocks **listed IPs** if connect attempts raw IP.

### Permit-only DNS without socket permit-only

**Hole:** `PermitOnly` locks names but sockets still allow arbitrary IPs in phase 1.

**Mitigation:** Document loudly; true egress lockdown = phase 2 defaults + rules. Optional phase 1 flag `SocketEnforceListOnly` (deny only CIDR, not default deny) — **not** full permit-only.

### TLS SNI / ESNI / ECH

**Hole:** Connection rules on **hostname** may not see intended SNI in filter API.

**Mitigation:** Phase 2 hostname rules are best-effort; prefer domain via DNS rules + IP rules.

### Split tunnel VPN

**Hole:** Traffic exits VPN interface; filter may see wrong interface or bypass corporate path.

**Mitigation:** Test matrix per major VPN clients (SafeRoom already has VPN DNS notes). May need `includeAllNetworks`-style MDM on VPN payloads outside Hall Pass scope.

## Policy and operations

### Fail-open sockets

**Hole:** Empty list allows all IPs while DNS also open — double gap.

**Mitigation:** Jamf `NO LIST` already; extend EA for filter state. Some fleets may want `SocketFailClosed` later (dangerous).

### List growth / memory

3M domains is fine for DNS; **CIDR count** from cookbook ~1.7k ranges — trivial. Rule JSON in phase 2 may be large — need size caps like `maxListBytes`.

### MDM `VendorConfig` size limits

**Risk:** Large inline policy in profile exceeds profile size.

**Mitigation:** URL-only for list + rules; profile only URLs and auth references.

### `ProviderDesignatedRequirement` drift

SafeRoom already learned this breaks silently ([mdm.md](../mdm.md)). **Two** designated requirements in phase 1 (DNS + filter).

**Mitigation:** `make package` generates both from signed extension; CI check.

### User-approved MDM without non-removable

**Risk:** User disables filter in System Settings.

**Mitigation:** `NonRemovableSystemExtensions` + filter payload; enterprise profile; status `TAMPERED` / `DISABLED` detection in Jamf script.

## Santa / Workshop alignment

### Rule precedence bugs

**Risk:** Subtle mismatch with Workshop ordering → wrong allow/deny.

**Mitigation:** Port NPS test vectors if published; maintain local table-driven tests for tie-break.

### Private Santa extension

Cannot reuse their binary; only file format alignment.

### Workshop subscription features

Santa network extension gated on Workshop in NPS product. Hall Pass is independent; no dependency.

## Product / fork

### SafeRoom divergence

**Risk:** List format or MDM keys fork; cookbook serves both.

**Mitigation:** Keep `list.txt` compatible; extend format only with optional lines; document in cookbook when socket enforcement ships.

### Co-install SafeRoom + Hall Pass

**Broken** for DNS. Document uninstall.

### Apache 2.0 attribution

Keep LICENSE and note fork provenance in README.

## Enterprise-only (no consumer app)

**Hole:** Without `ConfiguredBy = app`, testing requires MDM or dev profiles every time.

**Mitigation:** Keep `SAFEROOM_DEV_CONTROLS`-style debug policy injection during development; not shipped to fleets.

## Unknowns (need spike to close)

| ID | Unknown |
|----|---------|
| U1 | Exact API for UDP flows in `NEFilterDataProvider` on macOS 15 |
| U2 | Whether hostname is available on `NEFilterSocketFlow` for outbound |
| U3 | Atomic rule file size limit readable from sandboxed data provider |
| U4 | Interaction with `com.apple.dnsSettings.managed` encrypted DNS profiles |
| U5 | Jamf Intune support for `FilterDataProviderDesignatedRequirement` in UI (may need custom mobileconfig) |

## Go / no-go gates

| Gate | Phase 1 | Phase 2 |
|------|---------|---------|
| MDM silent load both providers | Required | Required |
| `nc` to listed IPv4 blocked | Required | Required |
| Signing ID allow overrides feed | N/A | Required |
| Workshop JSON import | N/A | Required subset |
| IPv6 parity | No | Optional |