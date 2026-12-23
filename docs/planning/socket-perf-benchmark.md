# Socket filter performance benchmark (plan)

Goal: decide whether **verdict caching** or other optimizations are worth doing **after** a pre-release, using reproducible workloads on a real Mac—not to gate the first socket ship.

DNS at ~250k domains is proven in fleet. The open question is **per-flow cost** (`handleNewFlow`: CIDR trie + signing ID + rules) under connection-heavy desktop workloads.

## What we measure

| Signal | How |
|--------|-----|
| **Flows seen** | Delta of `counters.socketFlows` from `Hallpass --status` |
| **Blocks** | Delta of `counters.socketBlocked` |
| **netd CPU** | `ps` samples on `com.oldsalt.hallpass.netd` during workload (1 s interval) |
| **netd RSS** | Same |
| **Wall time** | Client command duration (brew, nix, scripted burst) |

Interpretation: compare **the same workload** with protection on (socket filter active) vs a documented baseline (protection off, or MonitorOnly if you only need DNS). The harness does not toggle protection for you.

## Workload tiers

Run in order: synthetic first (repeatable), then optional real-world.

### Tier A — Synthetic (in repo)

```sh
tools/harness/perf-socket.sh burst-tcp 200
tools/harness/perf-socket.sh burst-parallel 50
tools/harness/perf-socket.sh dns 500
tools/harness/perf-socket.sh wrap -- brew upgrade   # optional
```

- **burst-tcp**: new TCP connection each time → upper bound on `handleNewFlow` rate without TLS/apps.
- **burst-parallel**: concurrent connects → queue pressure in extension.
- **dns**: forwarded DNS lookups (list + rules on query path, not socket).

### Tier B — Desktop realistic (manual wrap)

| Workload | What it stresses | Caveat |
|----------|------------------|--------|
| **`brew upgrade`** | Many HTTPS connections to CDNs; moderate DNS | Mostly **unlisted** IPs; measures **per-connection overhead**, not CIDR drops |
| **Large **Nix** build** | Downloads, many short-lived processes, localhost + cache | Great mixed test; hard to automate identically |
| **Browser + heavy tab** | Parallel TLS, HTTP/2/3 | Manual; use Activity Monitor if needed |
| **Xcode resolve packages** | SwiftPM git/https | Good “developer Mac” proxy |

Use `perf-socket.sh wrap -- <your command>` to sample netd while the command runs.

### Tier C — Worst-case (optional)

Script that loops `curl` or `nc` with **no keep-alive** (new connection per request). Models chatty telemetry. If netd stays &lt;5–10% CPU on a modern Mac for hundreds/sec, caching is **nice-to-have** not **ship blocker**.

## Decision rubric (post pre-release)

| Observation | Action |
|-------------|--------|
| netd **&lt;2% CPU** median during brew/nix; flow rate matches connection count; users notice nothing | Ship; defer verdict cache; re-profile yearly |
| Spikes **&gt;15–20% CPU** sustained on typical laptops during normal apps | Spike **signing-ID cache** per audit token first, then bounded verdict LRU |
| Drops break specific apps | Policy/list issue, not perf |

## Ship vs optimize first

Reasonable path:

1. **Pre-release** with socket filter on the **same list** as DNS (targeted CIDR only), **MonitorOnly** available for pilot rings, status counters + Jamf EA unchanged in spirit.
2. Run this benchmark on **2–3** machines (M-series laptop, one Intel if fleet still has them, one “heavy dev” Nix/brew box).
3. **Only then** commit to caching work if Tier B/C justify it.

Correctness and bypass docs matter for pre-release; microsecond trie lookups are already done. Caching is an optimization with invalidation rules, not a prerequisite for the same DNS list at 250k domains.

## Baseline log (dev Mac)

Recorded with `/Applications` Hallpass, protection on, **cookbook-dev** list + 8 rules, macOS on **Apple M4**. Re-run with `tools/harness/perf-socket.sh` and update this table.

| Workload | Wall | Δ socketFlows | Δ queries | netd CPU avg / max | RSS avg |
|----------|------|---------------|-----------|-------------------|---------|
| `burst-tcp 200` | 11 s | +217 | +1 | 1.1% / 1.5% | ~15 MB |
| `burst-parallel 50` | 1 s | +51 | 0 | 0.7% / 1.3% | ~15 MB |
| `dns 300` | 4 s | +305* | +300 | 12.6% / 16.5% | ~15 MB |
| `wrap -- brew update` | 1 s (already current) | +11 | +3 | 0.2% / 0.4% | ~15 MB |
| `wrap -- brew upgrade` | 341 s | +829 | +56 | **0.1% / 3.7%** | ~16 MB |

\*System resolver activity during `dig` may bump socket counters; treat DNS CPU as the query-path signal, socket bursts as the connection-path signal.

**brew upgrade (2025-12-23):** Large formula bump (duckdb, imagemagick, opentofu, etc.); ~829 new socket flows over ~5.7 min with netd essentially idle (0.1% average CPU, 3.7% peak). Strong signal to ship socket filter without verdict caching on M-class desktops.

**Nix:** Not installed on the baseline Mac (`nix: command not found`). Run the same `wrap -- nix build …` on a Nix-heavy machine when available.