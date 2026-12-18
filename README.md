<img src="docs/images/icon.png" width="96" alt="Hallpass icon">

# Hallpass

**Fork of [SafeRoom](https://github.com/just-an-oldsalt/saferoom).** SafeRoom stays DNS-only. Hallpass adds **socket-level egress control** and, later, **Workshop-compatible network rules** for enterprise Mac fleets.

Phase 0 and phase 1 are in the tree. The app is `com.oldsalt.hallpass`. One system extension, `com.oldsalt.hallpass.netd`, hosts the DNS proxy and a socket filter. Outbound TCP and UDP to listed IPv4 ranges is blocked. Domain-only list lines stay on the DNS path. The shared library is the `HallpassCore` Swift package.

## Status

**Phase 1:** list-driven IPv4 socket enforcement, plus the existing DNS proxy. Workshop rules are still planning only.

Start here:

| Doc | Contents |
|-----|----------|
| [docs/planning/README.md](docs/planning/README.md) | Index and decisions log |
| [docs/planning/roadmap.md](docs/planning/roadmap.md) | Phase 1 (IPv4 list enforcement) and Phase 2 (Workshop rule sync, team/signing ID) |
| [docs/planning/architecture.md](docs/planning/architecture.md) | Extensions, MDM payloads, shared core |
| [docs/planning/phase1-ipv4.md](docs/planning/phase1-ipv4.md) | Phase 1 technical approach and spikes |
| [docs/planning/phase2-workshop-rules.md](docs/planning/phase2-workshop-rules.md) | Rule sync, evaluator, Santa alignment |
| [docs/planning/risks-and-holes.md](docs/planning/risks-and-holes.md) | What can fail, bypasses, unknowns |
| [docs/planning/rename-from-saferoom.md](docs/planning/rename-from-saferoom.md) | Checklist before writing code |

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