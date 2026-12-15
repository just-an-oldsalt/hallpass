<img src="docs/images/icon.png" width="96" alt="Old Pass icon">

# Old Pass

**Planning fork of [SafeRoom](https://github.com/just-an-oldsalt/saferoom).** SafeRoom stays DNS-only; Old Pass adds **socket-level egress control** and (later) **Workshop-compatible network rules** for enterprise Mac fleets.

This repository is a full copy of SafeRoom’s codebase **as of the fork**. Product rename, bundle IDs, and new extensions are not implemented yet. Until then, it still builds as SafeRoom under `com.oldsalt.saferoom`.

## Status

**Planning phase only** — no network filter implementation yet.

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

| | SafeRoom | Old Pass |
|--|----------|----------|
| Scope | DNS threat lists, permit-only, MDM | Same list pipeline **plus** IP/socket enforcement and app-scoped rules |
| Audience | Simple enterprise + optional app-only setup | Enterprise MDM (no consumer “prompt” roadmap) |
| Repo | `just-an-oldsalt/saferoom` | `just-an-oldsalt/oldpass` (private) |

Apache 2.0 applies. SafeRoom attribution remains in [LICENSE](LICENSE).

## Build (unchanged from fork)

```sh
make test
make open
```

Use [docs/building.md](docs/building.md) and `Config/Identity.xcconfig` until the rename checklist is done.