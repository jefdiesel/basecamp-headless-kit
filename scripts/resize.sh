#!/usr/bin/env bash
. "$(dirname "$0")/_env.sh"
# resize.sh <RUN> <width> <height>: float and resize ONLY that run's window (sway matches by pid).
RUN=$1 W=$2 H=$3; HR=$HEADLESS_ROOT; SWAY_DIR=${SWAY_DIR:-$HR/headless-ui}
X=$SWAY_DIR/xdg; SOCK=$(ls $X/sway-ipc.*.sock | head -1)
SM=$(dirname "$(ls -d /nix/store/*-sway-unwrapped-1.*/bin/sway | head -1)")/swaymsg
ok=1
for pid in $(ps -eo pid=,args= | awk -v d="--user-dir $HR/headless-ui-runs/$RUN/user" 'index($0, d) {print $1}'); do
  XDG_RUNTIME_DIR=$X SWAYSOCK=$SOCK $SM -q "[pid=$pid] floating enable, resize set $W $H, move position 20 20" 2>/dev/null && { echo "resized $RUN ($pid) to ${W}x$H"; ok=0; }
done
exit $ok
