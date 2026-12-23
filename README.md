<img src="docs/images/icon.png" width="96" alt="Hallpass icon">

# Hallpass

**Fork of [SafeRoom](https://github.com/just-an-oldsalt/saferoom).** SafeRoom stays DNS-only. Hallpass adds **socket-level egress control** and, later, **Workshop-compatible network rules** for enterprise Mac fleets.

The app is `com.oldsalt.hallpass`. One system extension, `com.oldsalt.hallpass.netd`, hosts the DNS proxy and a socket filter. Outbound TCP and UDP to listed IPv4 ranges is blocked. Domain-only list lines stay on the DNS path. The shared library is the `HallpassCore` Swift package.

## Status

**Phase 0 and Phase 1 are complete** (identity, MDM, DNS + IPv4 socket enforcement). **Phase 2** adds `RulesURL` JSON sync, Workshop-shaped evaluator, and per-app socket/DNS rules on top of the threat list.

Fleet sign-off checklist: [docs/phase1-validation.md](docs/phase1-validation.md).

Start here:

| Doc | Contents |
|-----|----------|
| [docs/planning/README.md](docs/planning/README.md) | Index and decisions log |
| [docs/planning/roadmap.md](docs/planning/roadmap.md) | Phase 1 (IPv4 list enforcement) and Phase 2 (Workshop rule sync, team/signing ID) |
| [docs/planning/architecture.md](docs/planning/architecture.md) | Extensions, MDM payloads, shared core |
| [docs/planning/phase1-ipv4.md](docs/planning/phase1-ipv4.md) | Phase 1 technical approach and spikes |
| [docs/planning/phase2-workshop-rules.md](docs/planning/phase2-workshop-rules.md) | Rule sync, evaluator, Santa alignment |
| [docs/planning/risks-and-holes.md](docs/planning/risks-and-holes.md) | What can fail, bypasses, unknowns |
| [docs/phase1-validation.md](docs/phase1-validation.md) | Phase 1 on-device sign-off matrix |
| [docs/harness.md](docs/harness.md) | Dev cookbook + automated enforcement sweep |
| [docs/security-assessment.md](docs/security-assessment.md) | Bypass and exploit review (living doc) |
| [docs/planning/rename-from-saferoom.md](docs/planning/rename-from-saferoom.md) | Phase 0 rename checklist (complete) |

## Relationship to SafeRoom

| | SafeRoom | Hallpass |
|--|----------|----------|
| Scope | DNS threat lists, permit-only, MDM | Same list pipeline **plus** IP/socket enforcement and app-scoped rules |
| Audience | Simple enterprise + optional app-only setup | Enterprise MDM (no consumer “prompt” roadmap) |
| Repo | `just-an-oldsalt/saferoom` | [`just-an-oldsalt/hallpass`](https://github.com/just-an-oldsalt/hallpass) (private) |

Apache 2.0 applies. SafeRoom attribution remains in [LICENSE](LICENSE).

## Build

```sh
make test
make open
```

**Menu bar agent:** ships in the same pkg as Hallpass ([docs/agent.md](docs/agent.md)). `make release package` installs **Hallpass Agent.app** beside **Hallpass.app** in `/Applications`.

Identity is `Config/Identity.xcconfig` (`HALLPASS_TEAM_ID`, `HALLPASS_APP_ID`). See [docs/building.md](docs/building.md).