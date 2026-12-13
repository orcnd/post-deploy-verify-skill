#!/usr/bin/env bash
# wait_for_version.sh: poll a deployed URL until it serves the expected commit SHA, or give up.
#
#   wait_for_version.sh --url URL --sha SHA [--header NAME] [--timeout SEC] [--interval SEC] [--max-interval SEC]
#                       [--log FILE]
#
#   --url       a version marker: /version.txt, /api/version, /health, or a page whose HTML carries the SHA
#               (meta tag, data attribute, footer). Without --header the response body is searched.
#   --sha       the commit you shipped (full or short, at least 7 hex chars).
#   --header    read this response header instead of the body (e.g. x-commit-sha, x-vercel-id is NOT a sha).
#   --timeout   total seconds to wait (default 900). Pick about 3x the usual deploy time.
#   --interval  first wait between polls (default 5); it grows x1.5 per poll up to --max-interval (default 60).
#   --log       append every observation to this file (evidence).
#
# Exit codes: 0 LIVE (the expected SHA is served)
#             1 NOT LIVE (timeout; prints the SHA that was served instead, if any)
#             2 usage error
#             3 UNREACHABLE for the whole wait (no successful response at all)
# The last line printed is always a one-line verdict that can be pasted into a report.
set -u
url="" sha="" header="" timeout=900 interval=5 max_interval=60 log=""
while [ $# -gt 0 ]; do
  case "$1" in
    --url) url="$2"; shift 2 ;;
    --sha) sha="$2"; shift 2 ;;
    --header) header="$2"; shift 2 ;;
    --timeout) timeout="$2"; shift 2 ;;
    --interval) interval="$2"; shift 2 ;;
    --max-interval) max_interval="$2"; shift 2 ;;
    --log) log="$2"; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "$url" ] && [ -n "$sha" ] || { echo "usage: $0 --url URL --sha SHA [--timeout SEC]" >&2; exit 2; }
sha=$(printf '%s' "$sha" | tr 'A-F' 'a-f')
[[ "$sha" =~ ^[0-9a-f]{7,40}$ ]] || { echo "--sha must be 7-40 hex chars, got: $sha" >&2; exit 2; }
short=${sha:0:7}
[ -n "$log" ] && mkdir -p "$(dirname "$log")"

note() { local line="$(date -u +%Y-%m-%dT%H:%M:%SZ) $*"; echo "$line"; [ -n "$log" ] && echo "$line" >> "$log"; return 0; }

start=$(date +%s); polls=0; seen_ok=0; last_observed="" last_status=""
note "waiting for $url to serve $short (timeout ${timeout}s)"
while :; do
  polls=$((polls + 1))
  if [ -n "$header" ]; then
    resp=$(curl -sS -L -o /dev/null -D - --max-time 20 -H 'Cache-Control: no-cache' "$url" 2>&1)
    code=$(printf '%s\n' "$resp" | awk 'toupper($1) ~ /^HTTP\// {c=$2} END {print c}')
    hay=$(printf '%s\n' "$resp" | grep -i "^$header:" | tail -1)
  else
    body=$(curl -sS -L --max-time 20 -H 'Cache-Control: no-cache' -w '\n__HTTP_CODE__%{http_code}' "$url?_pdv=$(date +%s)" 2>&1)
    code=${body##*__HTTP_CODE__}
    hay=${body%__HTTP_CODE__*}
  fi
  hay_l=$(printf '%s' "$hay" | tr 'A-F' 'a-f')
  observed=$(printf '%s' "$hay_l" | grep -oE '\b[0-9a-f]{7,40}\b' | head -1)
  elapsed=$(( $(date +%s) - start ))
  last_status=$code
  if [[ "$code" =~ ^2 ]]; then seen_ok=1; fi
  [ -n "$observed" ] && last_observed=$observed
  if [[ "$code" =~ ^2 ]] && printf '%s' "$hay_l" | grep -q "$short"; then
    note "poll $polls: HTTP $code, marker contains $short"
    note "LIVE: $url serves $short after ${elapsed}s ($polls polls)"
    exit 0
  fi
  note "poll $polls: HTTP ${code:-none}, observed ${observed:-no sha}"
  if [ "$elapsed" -ge "$timeout" ]; then break; fi
  sleep_for=$interval
  [ $((elapsed + sleep_for)) -gt "$timeout" ] && sleep_for=$((timeout - elapsed))
  [ "$sleep_for" -lt 1 ] && sleep_for=1
  sleep "$sleep_for"
  interval=$(python3 -c "print(min(int($interval*1.5+0.5), $max_interval))" 2>/dev/null || echo "$interval")
done
elapsed=$(( $(date +%s) - start ))
if [ "$seen_ok" = 0 ]; then
  note "UNREACHABLE: $url gave no successful response in ${elapsed}s ($polls polls, last HTTP ${last_status:-none})"
  exit 3
fi
note "NOT LIVE: after ${elapsed}s ($polls polls) $url still serves ${last_observed:-no recognisable sha}, expected $short"
exit 1
