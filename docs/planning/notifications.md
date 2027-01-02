# Local block notifications

macOS banners and in-app **Recent blocks** for DNS and socket policy, without `EventURL`.

## Shipped (`feature/notifications`)

| Piece | Notes |
|-------|--------|
| `LocalAlertFeed` + `SharedAlertStore` | App group `UserDefaults`; DNS proxy and socket filter share one sequence |
| `BlockAlertNotifier` | Shared prefs: `hallpass.agent.notifyBlocks`, `hallpass.agent.notifyMonitor`; 5s coalesce on kind+subtitle+rule; enforce blocks play sound |
| `SocketBlockContext` | Rule name/source on socket drops; feed blocks use `feed-cidr` |
| **Hallpass Agent** | Menu recent list (with rule line) + banners; poll ~1.5s |
| **Hallpass** window | **Alerts** section (toggles, Notification Settings link, open agent); **Recent blocks**; polls status when active, alerts always ~2s |
| Harness | `manual-terminal-allow` documents signing-ID limits (`nc` ≠ Terminal.app) |
| Docs | `docs/harness.md` notification checklist; `docs/agent.md` fleet notes |

## Quick test

```sh
tools/harness/apply-dev-policy.sh   # or --enable-dev-harness after install
open -g -a "Hallpass Agent"
# Notify on blocks ON; allow notifications for Hallpass and Hallpass Agent
nc -z -w 2 198.51.100.1 443
dig +short block-harness.oldsalt.zone
```

Expect **Recent blocks** in Hallpass and Agent, and a banner from whichever app is polling (typically Agent in the background). Hallpass also banners while its window is open; duplicate banners within five seconds for the same event are coalesced per app.
