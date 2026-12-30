# Local block notifications

macOS banners and in-app **Recent blocks** for DNS and socket policy, without `EventURL`.

## Shipped (baseline on `feature/notifications`)

| Piece | Notes |
|-------|--------|
| `LocalAlertFeed` + `SharedAlertStore` | App group `UserDefaults`; DNS proxy and socket filter share one sequence |
| `BlockAlertNotifier` | Shared prefs: `hallpass.agent.notifyBlocks`, `hallpass.agent.notifyMonitor` |
| **Hallpass Agent** | Menu recent list + `UNUserNotificationCenter`; poll ~1.5s |
| **Hallpass** window | **Recent blocks** section; polls status when active, alerts always ~2s |
| Harness | `manual-terminal-allow` documents signing-ID limits (`nc` ≠ Terminal.app) |

## Backlog (this branch)

1. **Main app prefs** — Notify toggles in Hallpass window (not only Agent menu); link to System Settings when denied.
2. **Delivery polish** — Optional coalesce (same app + target within N seconds); critical sound only for enforce blocks.
3. **Visibility** — Show rule name or feed vs rules source in subtitle when cheap to add from extension.
4. **Fleet** — Document that notifications are per-user, Agent optional; no MDM keys yet.
5. **Validation** — Short checklist in `docs/harness.md`: trigger DNS + socket block, expect Agent + GUI + one banner.

## Quick test

```sh
tools/harness/apply-dev-policy.sh   # or --enable-dev-harness after install
open -g -a "Hallpass Agent"
# Notify on blocks ON; allow notifications
nc -z -w 2 198.51.100.1 443
dig +short block-harness.oldsalt.zone
```

Expect **Recent blocks** in Hallpass and a banner from Agent (or Hallpass while window open).