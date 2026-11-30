#!/usr/bin/env bash
# bc-run.sh start|stop — an isolated Basecamp on the headless sway, driven by the QML inspector.
# bc-run.sh start|restart|stop|term: restart keeps the run's profile and config (an app restart mid-test or
# mid-film), term stops it with SIGTERM and waits (stop is SIGKILL).
#   RUN=<name>     REQUIRED. Separates parallel runs: profile dir, instance id, window.
#   PORT=<n>       inspector port (default 3768); give every parallel run its own.
#   BIN=<path>     a Basecamp build WITH the inspector (nix: .#bin-bundle-dir-inspector) → bin/LogosBasecamp
#   PROFILE=<dir>  a user dir to copy as the starting profile (modules/plugins); copied fresh each start
#   SHELL_SO=<so>  optional: a shell package main_ui.so to put into the profile's plugins/basecampium
#   SHELL=<id>     optional: [BasecampShell] shell= (e.g. basecampium); default: built-in
#   HEADLESS_ROOT=<dir>  where the compositor and runs live (default $TMPDIR/basecamp-headless)
#   SWAY_DIR=<dir> the headless compositor (scripts/sway-up.sh), default $HEADLESS_ROOT/headless-ui
#   NOTIFY=1       run a fake org.freedesktop.Notifications on a private bus (logs to $R/notifyd.log)
#   CONF="…"      extra lines for LogosBasecamp.conf (e.g. "[ShellRoles]\npackages=alt_packages"; printf escapes)
#   ENV="K=V …"    extra environment for Basecamp (e.g. BASECAMP_NOTIFY_SELFTEST_APP=receiver_ui)
set -u
. "$(dirname "$0")/_env.sh"
HERE="$(cd "$(dirname "$0")" && pwd)"
[ -n "${RUN:-}" ] || { echo "bc-run.sh: set RUN=<name>" >&2; exit 2; }
HR=$HEADLESS_ROOT
PORT=${PORT:-3768}; SWAY_DIR=${SWAY_DIR:-$HR/headless-ui}
R=$HR/headless-ui-runs/$RUN
case "${1:-}" in
start|restart)
  [ -x "${BIN:-}" ] || { echo "bc-run.sh: BIN must be an inspector build's bin/LogosBasecamp" >&2; exit 2; }
  eval "$("$HERE/sway-up.sh" "$SWAY_DIR" | sed 's/^/export /')"
  if [ "$1" = start ]; then
  rm -rf "$R"; mkdir -p "$R/config/Logos" "$R/cache" "$R/data"
  if [ -n "${PROFILE:-}" ]; then cp -a "$PROFILE" "$R/user"; chmod -R u+w "$R/user"; rm -rf "$R/user/logs"; else mkdir -p "$R/user"; fi
  fi
  rm -rf "$R/cache"/*
  if [ -n "${SHELL_SO:-}" ]; then mkdir -p "$R/user/plugins/basecampium"; cp -f "$SHELL_SO" "$R/user/plugins/basecampium/main_ui.so"; fi
  { echo "[BasecampShell]"; echo "layout=sidebar"; case "${SHELL:-}" in ""|*/*) ;; *) echo "shell=$SHELL" ;; esac; echo; echo "[LogosDesignSystem]"; echo "theme=dark"; [ -n "${CONF:-}" ] && { echo; printf "${CONF}\n"; }; } > "$R/config/Logos/LogosBasecamp.conf"
  BUS=()
  if [ "${NOTIFY:-}" = 1 ]; then
    dbus-daemon --session --fork --print-address=1 --print-pid=1 > "$R/bus"
    BUS=(DBUS_SESSION_BUS_ADDRESS="$(head -1 "$R/bus")")
    env "${BUS[@]}" setsid nohup python3 "$HERE/fake_notifyd.py" "$R/notifyd.log" > "$R/notifyd.err" 2>&1 < /dev/null &
    sleep 1
  fi
  env XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" WAYLAND_DISPLAY="$WAYLAND_DISPLAY" QT_QPA_PLATFORM=wayland \
      XDG_CONFIG_HOME="$R/config" XDG_CACHE_HOME="$R/cache" XDG_DATA_HOME="$R/data" QT_FORCE_STDERR_LOGGING=1 \
      LOGOS_INSTANCE_ID=$(printf %s "$RUN" | sha1sum | cut -c1-12) QML_INSPECTOR_PORT=$PORT \
      "${BUS[@]}" ${ENV:-} \
      setsid nohup "$BIN" --user-dir "$R/user" > "$R/run.log" 2>&1 < /dev/null &
  for i in $(seq 1 60); do ss -ltn | grep -q ":$PORT " && break; sleep 1; done
  ss -ltn | grep -q ":$PORT " && echo "up: RUN=$RUN port=$PORT log=$R/run.log" || { echo "inspector not listening on $PORT; see $R/run.log" >&2; exit 1; }
  ;;
stop|term)
  if [ "$1" = term ]; then
    for p in $(ps -eo pid=,args= | awk -v d="--user-dir $R/user" 'index($0, d) {print $1}'); do kill -TERM "$p" 2>/dev/null; done
    for i in $(seq 1 20); do ps -eo args= | grep -qF -- "--user-dir $R/user" || break; sleep 1; done
  fi
  # Exact matches only: never pkill a pattern that could match your own shell or another run.
  for p in $(ps -eo pid=,args= | awk -v d="--user-dir $R/user" 'index($0, d) {print $1}'); do kill -9 "$p" 2>/dev/null; done
  for p in $(ps -eo pid=,args= | awk -v f="fake_notifyd.py $R/notifyd.log" 'index($0, f) {print $1}'); do kill "$p" 2>/dev/null; done
  [ -f "$R/bus" ] && kill "$(sed -n 2p "$R/bus")" 2>/dev/null
  echo "stopped RUN=$RUN"
  ;;
*) echo "usage: RUN=<name> [PORT= BIN= PROFILE= SHELL_SO= SHELL= NOTIFY=1 ENV=] bc-run.sh start|stop" >&2; exit 2 ;;
esac
