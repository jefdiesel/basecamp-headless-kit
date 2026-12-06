#!/usr/bin/env bash
# run-journeys.sh <journeys-dir> [out-dir]: run every *.journey in a fresh, isolated test Basecamp (one at a time),
# then print a pass/fail table. Each journey may start with header comments:
#   # profile: <dir>      a user dir to copy as the starting profile (relative to the journeys dir), or "fresh"
#   # size: <W> <H>       window size before the first step (default 1280 800)
# Uses bc-run-mac.sh (BIN, ENV and the rest come from the environment / the kit config), RUN=jr-<journey>,
# PORT from JOURNEY_PORT (default 3850). Exit 0 only if every journey passed.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../_env.sh"
JD=$(cd "${1:?usage: run-journeys.sh <journeys-dir> [out-dir]}" && pwd)
OUT=${2:-$HEADLESS_ROOT/journey-results}; mkdir -p "$OUT"
export PORT=${JOURNEY_PORT:-3850} QML_INSPECTOR_PORT=${JOURNEY_PORT:-3850}
fails=0; rows=()
for j in "$JD"/*.journey; do
  [ -f "$j" ] || continue
  name=$(basename "$j" .journey)
  prof=$(sed -n 's/^# *profile: *//p' "$j" | head -1)
  size=$(sed -n 's/^# *size: *//p' "$j" | head -1); [ -n "$size" ] || size="1280 800"
  export RUN="jr-$name"
  case "$prof" in ""|fresh) unset PROFILE ;; /*) export PROFILE=$prof ;; *) export PROFILE=$JD/$prof ;; esac
  /bin/bash "$HERE/bc-run-mac.sh" stop > /dev/null 2>&1
  if ! /bin/bash "$HERE/bc-run-mac.sh" start > "$OUT/$name.start.log" 2>&1; then
    rows+=("FAIL  $name  (did not start: $OUT/$name.start.log)"); fails=$((fails + 1)); continue
  fi
  sleep 3
  /bin/bash "$HERE/resize-mac.sh" "$RUN" $size > /dev/null 2>&1
  node "$HERE/../journey.mjs" "$j" --out "$OUT" --run "$RUN" > "$OUT/$name.log" 2>&1; rc=$?
  # QML errors during the journey count as a failure too.
  qerr=$(grep -cE "Failed to (compile|load)|\.qml:[0-9]+.*(Error|TypeError|ReferenceError)|is not a type" "$HEADLESS_ROOT/headless-ui-runs/$RUN/run.log" 2>/dev/null)
  /bin/bash "$HERE/bc-run-mac.sh" stop > /dev/null 2>&1
  secs=$(tail -1 "$OUT/$name.log" | sed -n 's/.* in \([0-9.]*\) s$/\1/p')
  if [ $rc -eq 0 ] && [ "${qerr:-0}" = 0 ]; then rows+=("PASS  $name  ${secs}s")
  else
    fails=$((fails + 1))
    why=$(grep -m1 -A1 '^FAIL' "$OUT/$name.log" | tail -1 | sed 's/^ *//' | cut -c1-160)
    [ "${qerr:-0}" != 0 ] && why="$why${why:+; }$qerr QML error line(s) in run.log"
    rows+=("FAIL  $name  ${secs}s  $why")
  fi
done
printf '%s\n' "${rows[@]}" | tee "$OUT/SUMMARY.txt"
echo "$(( ${#rows[@]} - fails ))/${#rows[@]} journeys passed (results: $OUT)"
[ $fails -eq 0 ]
