#!/usr/bin/env bash
# Sample netd CPU/RSS while running socket/DNS stress or wrapping a real command.
#
#   tools/harness/perf-socket.sh burst-tcp 200
#   tools/harness/perf-socket.sh burst-parallel 40
#   tools/harness/perf-socket.sh dns 300
#   tools/harness/perf-socket.sh wrap -- brew upgrade
#
# See docs/planning/socket-perf-benchmark.md

set -euo pipefail

HALLPASS="${HALLPASS:-/Applications/Hallpass.app/Contents/MacOS/Hallpass}"
INTERVAL="${INTERVAL:-1}"

netd_pid() { pgrep -f com.oldsalt.hallpass.netd | head -1; }

status_counters() {
  "$HALLPASS" --status 2>/dev/null | jq -r '
    [
      .counters.socketFlows // 0,
      .counters.socketBlocked // 0,
      .counters.queries // 0,
      .counters.blockedQueries // 0
    ] | @tsv' 2>/dev/null || echo "0	0	0	0"
}

sample_loop() {
  local pid="$1"
  local out="$2"
  echo "elapsed_sec	cpu_pct	rss_kb" >"$out"
  local t=0
  while true; do
    read -r cpu rss <<<"$(ps -p "$pid" -o %cpu=,rss= 2>/dev/null | tr -s ' ')"
    echo "$t	${cpu:-0}	${rss:-0}" >>"$out"
    sleep "$INTERVAL"
    t=$((t + INTERVAL))
  done
}

summarize_samples() {
  local f="$1"
  awk -F'\t' 'NR>1 {cpu+=$2; rss+=$3; n++; if($2>m)m=$2} END {
    if(n==0){print "samples=0"; exit}
    printf "samples=%d cpu_avg=%.1f cpu_max=%.1f rss_avg_kb=%.0f\n", n, cpu/n, m, rss/n
  }' "$f"
}

run_wrapped() {
  local samples
  samples="$(mktemp)"
  local pid
  pid="$(netd_pid)"
  if [[ -z "$pid" ]]; then
    echo "error: com.oldsalt.hallpass.netd not running" >&2
    exit 1
  fi
  read -r f0 b0 q0 bd0 <<<"$(status_counters)"
  echo "netd pid=$pid | before: socketFlows=$f0 socketBlocked=$b0 queries=$q0 blockedQueries=$bd0"
  sample_loop "$pid" "$samples" &
  local sampler=$!
  local t0=$SECONDS
  "$@"
  local elapsed=$((SECONDS - t0))
  kill "$sampler" 2>/dev/null || true
  wait "$sampler" 2>/dev/null || true
  read -r f1 b1 q1 bd1 <<<"$(status_counters)"
  echo "elapsed=${elapsed}s | after: socketFlows=$f1 (+$((f1 - f0))) socketBlocked=$b1 (+$((b1 - b0))) queries=$q1 (+$((q1 - q0))) blockedQueries=$bd1 (+$((bd1 - bd0)))"
  echo "--- netd during workload ---"
  summarize_samples "$samples"
  rm -f "$samples"
}

burst_tcp() {
  local n="${1:-100}"
  run_wrapped bash -c 'for i in $(seq 1 '"$n"'); do nc -z -w 1 1.1.1.1 443 >/dev/null 2>&1; done'
}

burst_parallel() {
  local n="${1:-30}"
  run_wrapped bash -c 'for i in $(seq 1 '"$n"'); do nc -z -w 2 1.1.1.1 443 >/dev/null 2>&1 & done; wait'
}

dns_burst() {
  local n="${1:-200}"
  run_wrapped bash -c 'for i in $(seq 1 '"$n"'); do dig +time=1 +tries=1 +short github.com A >/dev/null 2>&1; done'
}

usage() {
  echo "usage: perf-socket.sh burst-tcp N | burst-parallel N | dns N | wrap -- COMMAND..." >&2
  exit 2
}

[[ $# -ge 1 ]] || usage
case "$1" in
  burst-tcp) shift; burst_tcp "${1:-200}" ;;
  burst-parallel) shift; burst_parallel "${1:-40}" ;;
  dns) shift; dns_burst "${1:-300}" ;;
  wrap)
    shift
    [[ "${1:-}" == "--" ]] || usage
    shift
    [[ $# -gt 0 ]] || usage
    if ! command -v "$1" >/dev/null 2>&1; then
      echo "error: command not found: $1" >&2
      exit 127
    fi
    run_wrapped "$@"
    ;;
  *) usage ;;
esac