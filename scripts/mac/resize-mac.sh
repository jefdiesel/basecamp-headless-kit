#!/usr/bin/env bash
# resize-mac.sh <RUN> <width> <height>: resize ONLY that run's window (points), top-left at 20,40.
# No Accessibility permission needed: bc-run-mac.sh loads window-shim.m into the run, which watches
# $R/window-size and resizes its own window. (System Events shows an untrusted script zero windows.)
set -u
[ $# -ge 3 ] || { echo "usage: resize-mac.sh <RUN> <width-pt> <height-pt>" >&2; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../_env.sh"
RUN=$1 W=$2 H=$3
R=$HEADLESS_ROOT/headless-ui-runs/$RUN
[ -d "$R" ] || { echo "resize-mac.sh: no run $RUN under $HEADLESS_ROOT" >&2; exit 1; }
printf '%s %s\n' "$W" "$H" > "$R/window-size"
# Wait for the shim to apply it (it polls every 0.5 s and logs "[window-shim] resized to W H").
for i in 1 2 3 4 5 6 7 8 9 10; do
  grep -q "\[window-shim\] resized to $W $H\$" "$R/run.log" 2>/dev/null && { echo "resized $RUN to ${W}x$H"; exit 0; }
  sleep 0.5
done
echo "resize-mac.sh: the run did not confirm the resize (started before window-shim existed? restart it)" >&2
exit 1
