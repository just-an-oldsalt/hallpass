# Phase 2 validation record

Workshop-shaped rules via `RulesURL` on top of Phase 1 list enforcement. Run against `/Applications/Hallpass.app` (`make release` / `make update`), protection on.

## MDM keys (add to DNS proxy `ProviderConfiguration`)

| Key | Example |
|-----|---------|
| `RulesURL` | `https://cookbook.oldsalt.zone/rules.json` |
| `RulesSHA256URL` | `https://cookbook.oldsalt.zone/rules.json.sha256` |
| `RulesRefreshSeconds` | `3600` |

Fixture in repo: `tools/fixtures/cookbook-rules.json` (SHA `4d1f80a9ecb8bc7bb924f596f14a149c68fdbe4354656319e205d39451f19f5f`).

For automated dev cookbook + DNS fixtures, see [harness.md](harness.md) and `tools/harness/sweep.sh`.

## Matrix

| # | Case | Expected | Result |
|---|------|----------|--------|
| 1 | `--status` with `RulesURL` | `rulesFeed` with rule count and sha prefix | **PASS** (2025-12-22): `ruleCount` 4, `lastAttempt.result` `accepted`, cookbook `rules.json` SHA check on |
| 2 | Terminal allow TEST-NET over feed CIDR | `nc` to listed TEST-NET allowed from Terminal only | **PARTIAL**: feed blocks `198.51.161.0/24` (not `198.51.100/24` in live cookbook). Agent `nc` blocked (`socketBlocked` rose). Terminal `nc` automated; fixture should add `198.51.100.0/24` to list or align rule CIDR with cookbook |
| 3 | DNS api hostname over domain deny | `dig api.rules-test.oldsalt.zone` resolves; sibling denied | **INCONCLUSIVE**: no public A records for `api`/`www` under `rules-test.oldsalt.zone` (NXDOMAIN upstream too). Need DNS fixtures with a resolving `api` host to exercise allow-over-deny |
| 4 | Monitor + rules deny | Traffic passes; would-block counters/logs rise | (not run) |
| 5 | Bad rules hash / JSON | Last-good rules; rejected attempt in status | (not run) |
| 6 | No `RulesURL` | Phase 1 behavior unchanged | (not run) |

### TestPolicy used (dev `/Applications`, build 28)

```sh
open /Applications/Hallpass.app --args -TestPolicy '<dict>
  <key>ListURL</key><string>https://cookbook.oldsalt.zone/list.txt</string>
  <key>ListSHA256URL</key><string>https://cookbook.oldsalt.zone/list.txt.sha256</string>
  <key>RulesURL</key><string>https://cookbook.oldsalt.zone/rules.json</string>
  <key>RulesSHA256URL</key><string>https://cookbook.oldsalt.zone/rules.json.sha256</string>
  <key>Sha256Check</key><true/>
  <key>MonitorOnly</key><false/>
</dict>'
```

Wait ~10s for proxy off/on cycle, then `/Applications/Hallpass.app/Contents/MacOS/Hallpass --status`.