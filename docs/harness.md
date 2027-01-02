# Hallpass validation harness

Automated checks for **cookbook-dev** feeds, Cloudflare DNS fixtures, and on-Mac enforcement. Use this before fleet releases and after install/upgrade work.

## Prerequisites

- **Hallpass** in `/Applications` (fleet or dev build from `make release && make install`).
- Protection **on**, enforce mode (not monitor-only).
- `dig`, `nc`, `curl`, `jq` on PATH.
- `npx wrangler login` when publishing cookbook-dev assets.

## One-time setup

1. Seed dev bucket (if empty): in the [cookbook](https://github.com/just-an-oldsalt/cookbook) repo, `tools/seed-dev-bucket.sh`.
2. Publish Hallpass overlay + harness rules:

   ```sh
   tools/harness/publish-dev-cookbook.sh
   ```

3. Apply enforce-mode cookbook-dev policy (list + `RulesURL`):

   ```sh
   tools/harness/apply-dev-policy.sh
   ```

   This runs `Hallpass --enable-dev-harness`. Development builds can still use
   `open -n … -TestPolicy` (`DEV_CONTROLS=1`); fleet pre-releases do not honor
   `-TestPolicy`.

Cloudflare DNS in zone **`oldsalt.zone`** (dashboard or API) should include:

| Name | Type | Content | Purpose |
|------|------|---------|---------|
| `api.rules-test` | A | `198.51.100.10` | DNS allow-over-domain-deny (forward path) |
| `www.rules-test` | A | `198.51.100.11` | Sibling still denied by rules |
| `nodata.harness` | A | `198.51.100.12` | Optional; rule denies name in proxy |
| `priority.harness` | A | `198.51.100.13` | Optional; priority deny rule |

After creating records, confirm with `dig @8.8.8.8 api.rules-test.oldsalt.zone A +short`. The sweep skips the allow-over-deny check until public DNS returns an answer.

Public TEST-NET addresses are not routed on the internet; `dig` through Hallpass still proves allow vs deny behavior.

## Full sweep

```sh
tools/harness/sweep.sh
```

Exit **0** only when every non-skipped check passes. Set `SKIP_REMOTE=1` to test only the local Mac. Set `MONITOR=1` when policy is monitor-only.

### What the sweep covers

| Area | Checks |
|------|--------|
| Cookbook-dev | `list.txt` / `rules.json` SHA sidecars; overlay lines |
| XPC | `--status` JSON, `rulesFeed` rule count |
| DNS | List block, rules-test allow/deny, priority hostname, nodata hostname |
| Socket | Feed CIDR `198.51.100.0/24`, rule-only `198.51.101.0/24`, default allow `203.0.113.5` |
| Manual | Terminal signing allow on `198.51.100.0/24` |

Harness rules live in `tools/harness/cookbook-dev-rules.json` (eight rules, one shape each). List overlay: `tools/harness/list-overlay.txt`.

## Notification validation

After policy is applied and protection is on:

1. Open **Hallpass** and confirm **Alerts** toggles; grant notifications if macOS prompts.
2. Run `open -g -a "Hallpass Agent"` and allow notifications for the agent too.
3. Trigger a **socket** block: `nc -z -w 2 198.51.100.1 443` (expect `socketBlocked` in `Hallpass --status`).
4. Trigger a **DNS** block: `dig +short block-harness.oldsalt.zone` through the system resolver (expect `NXDOMAIN` or harness denial).
5. Expect matching rows in **Recent blocks** (Hallpass window and agent menu). A banner should appear from the agent while it runs, or from Hallpass while its window is open.

Signing-ID caveat: outbound `nc` flows often appear as `com.apple.nc`, not `com.apple.Terminal`, so harness **Terminal allow** rules do not apply to that manual check. Use harness socket/feed CIDR expectations instead.

## Security testing

Bypass and exploitation angles (DoH, IPv6, XPC, supply chain, cache poisoning) are catalogued in [security-assessment.md](security-assessment.md). Each finding maps to harness IDs there; extend `sweep.sh` as those checks become automatable.

## Makefile

```sh
make harness-publish-dev   # R2 upload
make harness-sweep         # local sweep (assumes policy already applied)
make harness-perf-socket   # quick synthetic socket burst + netd CPU samples
```

Socket filter benchmarking (brew, Nix, `wrap --`): [planning/socket-perf-benchmark.md](planning/socket-perf-benchmark.md).