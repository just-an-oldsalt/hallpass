# Hallpass planning

Enterprise egress: **DNS sinkholing** (from SafeRoom) + **socket enforcement** (new) + **Workshop-shaped rules** (phase 2).

## Product name

**Hallpass** — hall-pass metaphor for phase 2 app allowances (team ID / signing ID). Pairs with Old Salt tooling (`com.oldsalt.*`).

## Scope boundaries (agreed)

- **In:** MDM-deployed system extension(s), threat/permit lists, IPv4 CIDR enforcement (phase 1), Workshop-like rule JSON sync and process matchers (phase 2).
- **Out:** Consumer Little Snitch UX, interactive prompts, co-maintaining feature parity inside the SafeRoom repo.
- **SafeRoom:** remains the simple DNS product; bugfixes and list format may be ported **from** SafeRoom **to** Hallpass manually.

## Architecture decision (recommended)

Follow **Santa’s network extension layout** ([NPS network extension docs](https://northpole.security/docs/santa/deployment/network-extension)):

1. **One** system extension bundle (working name `*.netd`) hosting:
   - `NEDNSProxyProvider` (existing SafeRoom logic)
   - `NEFilterDataProvider` with `FilterSockets` (new socket control)
2. **Two** MDM payloads: `com.apple.dnsProxy.managed` + `com.apple.webcontent-filter` (`FilterType = Plugin`, `FilterSockets = true`, `FilterPackets = false` for phase 1).
3. **App** holds `NEFilterManager` / filter configuration; extension runs data provider. Extend existing app ↔ extension XPC for policy and rule store (Santa uses a similar split with `santanetd`).

**Not recommended for v1:** `NETransparentProxyProvider` via `com.apple.vpn.managed` / `VPNType = TransparentProxy`. It works for some vendors, but Santa and many EDR tools standardize on the **content filter** path for flow allow/deny with app attribution. Transparent proxy is a better fit when you must **relay** all traffic, not only verdict.

## Active branches

| Branch | Focus |
|--------|--------|
| `feature/notifications` | Local block alerts (Agent + GUI); see [notifications.md](notifications.md) |

## Open spikes (before phase 1 code)

| # | Question | Where answered |
|---|----------|----------------|
| 1 | Does one `SYSX` host both `dns-proxy` and `filter-data` provider classes? | [architecture.md](architecture.md) — Santa does; confirm in Xcode target |
| 2 | `NEFilterSocketFlow` signing ID on all outbound TCP/UDP? | [phase1-ipv4.md](phase1-ipv4.md) — spike on dev Mac |
| 3 | Single active content filter vs SafeRoom DNS-only profile conflict | [risks-and-holes.md](risks-and-holes.md) |
| 4 | VPN path changes with filter enabled | [risks-and-holes.md](risks-and-holes.md) — reuse SafeRoom upstream/path logic |

## Document history

| Date | Change |
|------|--------|
| 2025-12-14 | Initial fork planning from SafeRoom |