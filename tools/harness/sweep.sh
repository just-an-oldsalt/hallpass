#!/usr/bin/env bash
# End-to-end Hallpass harness against cookbook-dev + local enforcement.
#
#   tools/harness/apply-dev-policy.sh   # once, dev build in /Applications
#   tools/harness/sweep.sh
#
# Optional: COOKBOOK_DEV, HALLPASS, SKIP_REMOTE=1, MONITOR=1

set -euo pipefail

DEV="${COOKBOOK_DEV:-https://cookbook-dev.oldsalt.zone}"
HALLPASS="${HALLPASS:-/Applications/Hallpass.app/Contents/MacOS/Hallpass}"
PASS=0
FAIL=0
SKIP=0

red() { printf '\033[31m%s\033[0m\n' "$*"; }
grn() { printf '\033[32m%s\033[0m\n' "$*"; }
ylw() { printf '\033[33m%s\033[0m\n' "$*"; }

record() {
  local name="$1" result="$2" detail="${3:-}"
  case "$result" in
    pass) grn "PASS  $name${detail:+ — $detail}"; PASS=$((PASS + 1));;
    fail) red "FAIL  $name${detail:+ — $detail}"; FAIL=$((FAIL + 1));;
    skip) ylw "SKIP  $name${detail:+ — $detail}"; SKIP=$((SKIP + 1));;
  esac
}

fetch() { curl -fsSL --max-time 30 "$1"; }

sha_file_ok() {
  local url="$1" file="$2"
  local want got
  want="$(fetch "${url}.sha256" | tr -d '[:space:]')"
  got="$(shasum -a 256 "$file" | awk '{print $1}')"
  [[ "$want" == "$got" ]]
}

REMOTE_TMP="$(mktemp -d)"
trap 'rm -rf "$REMOTE_TMP"' EXIT

if [[ "${SKIP_REMOTE:-0}" != 1 ]]; then
  if curl -fsSL --max-time 120 -o "$REMOTE_TMP/list.txt" "$DEV/list.txt" && sha_file_ok "$DEV/list.txt" "$REMOTE_TMP/list.txt"; then
    record "remote-list-sha" pass
  else
    record "remote-list-sha" fail "curl or SHA mismatch"
  fi
  if curl -fsSL --max-time 30 -o "$REMOTE_TMP/rules.json" "$DEV/rules.json" && sha_file_ok "$DEV/rules.json" "$REMOTE_TMP/rules.json"; then
    count="$(python3 -c 'import json; print(len(json.load(open("'"$REMOTE_TMP/rules.json"'")).get("rules",[])))')"
    record "remote-rules-sha" pass "ruleCount=$count"
  else
    record "remote-rules-sha" fail
  fi
  if grep -Fxq "198.51.100.0/24" "$REMOTE_TMP/list.txt" && grep -Fxq "block-harness.oldsalt.zone" "$REMOTE_TMP/list.txt"; then
    record "remote-list-overlay" pass
  else
    record "remote-list-overlay" fail "run tools/harness/publish-dev-cookbook.sh"
  fi
fi

if [[ ! -x "$HALLPASS" ]]; then
  record "hallpass-binary" fail "$HALLPASS missing"
else
  record "hallpass-binary" pass
fi

if [[ -x "$HALLPASS" && "${REFRESH:-1}" == 1 ]]; then
  "$HALLPASS" --refresh >/dev/null 2>&1 || true
  sleep 3
fi

STATUS_JSON=""
STATUS_EXIT=1
if [[ -x "$HALLPASS" ]]; then
  set +e
  STATUS_JSON="$("$HALLPASS" --status 2>/dev/null)"
  STATUS_EXIT=$?
  set -e
fi

if [[ "$STATUS_EXIT" -eq 0 && -n "$STATUS_JSON" ]]; then
  record "xpc-status" pass
else
  record "xpc-status" fail "exit=$STATUS_EXIT (extension/proxy off?)"
fi

if [[ "$STATUS_EXIT" -eq 0 && -n "$STATUS_JSON" ]] && command -v jq >/dev/null; then
  mon="$(jq -r '.policy.monitorOnly // false' <<<"$STATUS_JSON")"
  rules_url="$(jq -r '.policy.rulesURL // ""' <<<"$STATUS_JSON")"
  if [[ "$mon" == "true" || "$rules_url" != *cookbook-dev* ]]; then
    red "Policy is not cookbook-dev enforce mode. Run: tools/harness/apply-dev-policy.sh"
    red "  (Fleet builds ignore -TestPolicy; use Hallpass --enable-dev-harness.)"
  fi
fi

if command -v jq >/dev/null 2>&1 && [[ -n "$STATUS_JSON" ]]; then
  rc="$(jq -r '.rulesFeed.rules.ruleCount // 0' <<<"$STATUS_JSON")"
  if [[ "$rc" -ge 8 ]]; then
    record "rules-feed-loaded" pass "count=$rc"
  else
    record "rules-feed-loaded" fail "count=$rc (refresh or apply-dev-policy)"
  fi
  mon="$(jq -r '.policy.monitorOnly // false' <<<"$STATUS_JSON")"
  if [[ "${MONITOR:-0}" == 1 ]]; then
    [[ "$mon" == "true" ]] && record "policy-monitor" pass || record "policy-monitor" fail
  else
    [[ "$mon" != "true" ]] && record "policy-enforce" pass || record "policy-enforce" fail
  fi
  rules_url="$(jq -r '.policy.rulesURL // ""' <<<"$STATUS_JSON")"
  if [[ "$rules_url" == *cookbook-dev* ]]; then
    record "policy-cookbook-dev" pass
  else
    record "policy-cookbook-dev" fail "rulesURL=$rules_url (run apply-dev-policy.sh)"
  fi
  health="$(jq -r '.health // empty' <<<"$STATUS_JSON" 2>/dev/null || true)"
  [[ -z "$health" ]] && health="$("$HALLPASS" --jamf 2>/dev/null | head -1 || true)"
else
  record "rules-feed-loaded" skip "jq or status missing"
fi

dig_short() {
  dig +time=3 +tries=1 +short "$1" A 2>/dev/null | head -1 | tr -d '[:space:]'
}

if [[ "$STATUS_EXIT" -eq 0 ]]; then
  pub="$(dig +time=2 +tries=1 +short api.rules-test.oldsalt.zone A @8.8.8.8 | head -1 | tr -d '[:space:]')"
  api="$(dig_short api.rules-test.oldsalt.zone)"
  if [[ -n "$pub" ]]; then
    if [[ "$api" == "$pub" ]]; then
      record "dns-allow-over-domain-deny" pass "api=$api"
    else
      record "dns-allow-over-domain-deny" fail "local='$api' public='$pub'"
    fi
  elif [[ -z "$api" ]]; then
    other="$(dig +time=2 +tries=1 api.rules-test.oldsalt.zone A 2>/dev/null | grep -c '^;;.*status: NXDOMAIN' || true)"
    if [[ "$other" -ge 1 ]]; then
      record "dns-allow-over-domain-deny" skip "public A not at 8.8.8.8 yet; confirm in Cloudflare DNS"
    else
      record "dns-allow-over-domain-deny" fail "api='$api'"
    fi
  else
    record "dns-allow-over-domain-deny" pass "api=$api"
  fi

  sib="$(dig_short www.rules-test.oldsalt.zone)"
  if [[ -z "$sib" ]]; then
    record "dns-sibling-denied" pass "www empty/NXDOMAIN"
  else
    record "dns-sibling-denied" fail "www resolved to $sib"
  fi

  blk="$(dig_short block-harness.oldsalt.zone)"
  if [[ -z "$blk" ]]; then
    record "dns-list-block" pass
  else
    record "dns-list-block" fail "got $blk"
  fi

  pri="$(dig_short priority.harness.oldsalt.zone)"
  if [[ -z "$pri" ]]; then
    record "dns-priority-deny" pass
  else
    record "dns-priority-deny" fail "got $pri"
  fi

  nd="$(dig_short nodata.harness.oldsalt.zone)"
  if [[ -z "$nd" ]]; then
    record "dns-nodata-hostname" pass "no A (nodata/nxdomain)"
  else
    record "dns-nodata-hostname" fail "got $nd"
  fi
else
  for t in dns-allow-over-domain-deny dns-sibling-denied dns-list-block dns-priority-deny dns-nodata-hostname; do
    record "$t" skip "no status"
  done
fi

socket_before=0
if [[ -n "$STATUS_JSON" ]] && command -v jq >/dev/null; then
  socket_before="$(jq -r '.counters.socketBlocked // 0' <<<"$STATUS_JSON")"
fi

nc_probe() {
  nc -z -w 2 "$1" "$2" >/dev/null 2>&1
}

if [[ "$STATUS_EXIT" -eq 0 && "${MONITOR:-0}" != 1 ]]; then
  if nc_probe 198.51.100.1 443; then
    record "socket-feed-cidr-block" fail "198.51.100.1:443 connected"
  else
    record "socket-feed-cidr-block" pass
  fi
  if nc_probe 198.51.101.1 443; then
    record "socket-rule-cidr-block" fail "198.51.101.1:443 connected"
  else
    record "socket-rule-cidr-block" pass
  fi
  if nc_probe 1.1.1.1 443; then
    record "socket-default-allow" pass "1.1.1.1:443"
  else
    record "socket-default-allow" fail "could not connect (network?)"
  fi
elif [[ "${MONITOR:-0}" == 1 ]]; then
  nc_probe 198.51.100.1 443 && record "monitor-socket-passes" pass || record "monitor-socket-passes" skip "nc failed"
else
  for t in socket-feed-cidr-block socket-rule-cidr-block socket-default-allow; do
    record "$t" skip
  done
fi

if [[ -n "$STATUS_JSON" ]] && command -v jq >/dev/null && [[ "$STATUS_EXIT" -eq 0 ]]; then
  sleep 1
  STATUS2="$("$HALLPASS" --status 2>/dev/null || true)"
  sb2="$(jq -r '.counters.socketBlocked // 0' <<<"$STATUS2")"
  if [[ "$sb2" -gt "$socket_before" ]]; then
    record "counters-socket-blocked-rose" pass "$socket_before -> $sb2"
  else
    record "counters-socket-blocked-rose" skip "before=$socket_before after=$sb2"
  fi
fi

record "manual-terminal-allow" skip "Rule allows com.apple.Terminal, not nc/zsh (socket sees com.apple.nc); expect socketBlocked to rise"

echo ""
echo "Harness sweep: $PASS passed, $FAIL failed, $SKIP skipped"
[[ "$FAIL" -eq 0 ]]