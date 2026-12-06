#!/usr/bin/env bash
# bc-run-mac.sh start|restart|stop|term — an isolated Basecamp on macOS (a normal desktop window,
# not headless) driven by the QML inspector, kept apart from the user's real Basecamp.
#   RUN=<name>     REQUIRED. Separates parallel runs: profile dir, fake HOME, instance id, prefs suffix.
#   PORT=<n>       inspector port (default 3768); give every parallel run its own.
#   BIN=<path>     a Basecamp build WITH the inspector (nix: .#bin-bundle-dir-inspector) → bin/LogosBasecamp
#                  Must NOT have hardened runtime (`codesign -dv` must show `flags=0x2(adhoc)`, not `runtime`),
#                  so DYLD_INSERT_LIBRARIES can load prefs-shim.dylib and isolate QSettings.
#   PROFILE=<dir>  a user dir to copy as the starting profile (modules/plugins); copied fresh each start
#   SHELL_SO=<dy>  optional: a shell package main_ui.dylib to put into the profile's plugins/basecampium
#   SHELL=<id>     optional: [BasecampShell] shell= (e.g. basecampium); default: built-in
#   HEADLESS_ROOT=<dir>  where runs and prefs-shim.dylib live (default $TMPDIR/basecamp-headless)
#   CONF="…"       optional extra INI lines (macOS native QSettings uses .plist, so INI CONF may not apply)
#   ENV="K=V …"    extra environment for Basecamp (e.g. BHK_PREFS_DEBUG=1)
#   OFFSCREEN=1   no window at all (Qt offscreen): clicks, screenshots and audits work, but icons draw
#                 blank and the title bar strip is wrong, so not for films (tested 2026-12-06, macOS 15)
# No sway and no NOTIFY=1 on macOS. Bash 3.2 compatible (/bin/bash on macOS).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../_env.sh"
[ -n "${RUN:-}" ] || { echo "bc-run-mac.sh: set RUN=<name>" >&2; exit 2; }
case "$RUN" in
  ""|.|..|*[!A-Za-z0-9._-]*) echo "bc-run-mac.sh: RUN must use only A-Z a-z 0-9 . _ -" >&2; exit 2 ;;
esac
if [ "${NOTIFY:-0}" != 0 ]; then
  echo "bc-run-mac.sh: NOTIFY=1 is Linux/D-Bus only and is not supported on macOS" >&2
  exit 2
fi
HR=$HEADLESS_ROOT
PORT=${PORT:-3768}
R=$HR/headless-ui-runs/$RUN
SHIM_SRC="$HERE/prefs-shim.c"
WIN_SRC="$HERE/window-shim.m"   # built into the same dylib: resize from inside, no Accessibility
SHIM_DYLIB="$HR/prefs-shim.dylib"

port_listening() {
  lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1
}

# Exact "--user-dir $R/user" match; flag and dir are passed separately so awk never matches its own argv.
run_pids() {
  # The app (exact "--user-dir $R/user") and its module hosts (logos_host has no --user-dir, but its
  # paths sit under "$R/user/"). Patterns are passed as awk variables, so awk never matches itself.
  ps -axww -o pid=,args= | awk -v flag="--user-dir" -v dir="$R/user" '
    BEGIN { d = flag " " dir; sub_ = dir "/" }
    {
      i = index($0, d)
      if (i > 0) { c = substr($0, i + length(d), 1); if (c == "" || c == " ") { print $1; next } }
      if (index($0, sub_) > 0) print $1
    }'
}

case "${1:-}" in
start|restart)
  [ -x "${BIN:-}" ] || { echo "bc-run-mac.sh: BIN must be an inspector build's bin/LogosBasecamp" >&2; exit 2; }
  # Hardened runtime causes dyld to ignore DYLD_INSERT_LIBRARIES, which would leak QSettings into real Basecamp.
  CS_INFO=$(codesign -dv "$BIN" 2>&1 || true)
  if printf '%s\n' "$CS_INFO" | grep -Eq 'flags=0x[0-9a-fA-F]+\(([^)]*,)?runtime(,[^)]*)?\)'; then
    echo "bc-run-mac.sh: $BIN has hardened runtime enabled (codesign -dv shows runtime); macOS ignores DYLD_INSERT_LIBRARIES so QSettings would leak into real Basecamp. Use an ad-hoc build without hardened runtime (flags=0x2(adhoc))." >&2
    exit 1
  fi
  if port_listening; then
    echo "bc-run-mac.sh: port $PORT is already listening; pick another PORT or stop the existing process" >&2
    exit 1
  fi
  # Build prefs-shim.dylib if missing or older than prefs-shim.c; refuse to start without it.
  if [ ! -f "$SHIM_SRC" ]; then
    echo "bc-run-mac.sh: missing $SHIM_SRC" >&2
    exit 1
  fi
  if [ ! -f "$SHIM_DYLIB" ] || [ "$SHIM_SRC" -nt "$SHIM_DYLIB" ] || [ "$WIN_SRC" -nt "$SHIM_DYLIB" ]; then
    mkdir -p "$HR"
    SHIM_TMP="$SHIM_DYLIB.tmp.$$"
    CLANG_OK=0
    if command -v xcrun >/dev/null 2>&1 && xcrun --find clang >/dev/null 2>&1; then
      if xcrun clang -dynamiclib -arch arm64 -fobjc-arc -framework CoreFoundation -framework AppKit -o "$SHIM_TMP" "$SHIM_SRC" "$WIN_SRC"; then
        CLANG_OK=1
      fi
    elif command -v clang >/dev/null 2>&1; then
      if clang -dynamiclib -arch arm64 -fobjc-arc -framework CoreFoundation -framework AppKit -o "$SHIM_TMP" "$SHIM_SRC" "$WIN_SRC"; then
        CLANG_OK=1
      fi
    fi
    if [ "$CLANG_OK" != 1 ] || [ ! -f "$SHIM_TMP" ]; then
      rm -f "$SHIM_TMP"
      echo "bc-run-mac.sh: failed to build $SHIM_DYLIB from $SHIM_SRC (need xcrun clang or clang)" >&2
      exit 1
    fi
    mv -f "$SHIM_TMP" "$SHIM_DYLIB"
  fi
  if [ "$1" = start ]; then
    # Delete ONLY this run's own shimmed domains (ending in .bhk-$RUN); never touch real domains.
    for p in "$HOME/Library/Preferences"/com.logos.*.bhk-"$RUN".plist \
             "$HOME/Library/Preferences"/co.logos.*.bhk-"$RUN".plist; do
      [ -f "$p" ] || continue
      dom=$(basename "$p" .plist)
      case "$dom" in
        com.logos.*.bhk-"$RUN"|co.logos.*.bhk-"$RUN")
          /usr/bin/defaults delete "$dom" >/dev/null 2>&1 || true
          ;;
      esac
    done
    rm -rf "$R"
    mkdir -p "$R/home/Library/Preferences/Logos" \
             "$R/home/Library/Application Support" \
             "$R/home/Library/Caches" \
             "$R/config/Logos" "$R/cache" "$R/data"
    if [ -n "${PROFILE:-}" ]; then
      cp -a "$PROFILE" "$R/user"
      chmod -R u+w "$R/user"
      rm -rf "$R/user/logs"
    else
      mkdir -p "$R/user"
    fi
  else
    mkdir -p "$R/home/Library/Preferences/Logos" \
             "$R/home/Library/Application Support" \
             "$R/home/Library/Caches" \
             "$R/config/Logos" "$R/cache" "$R/data" "$R/user"
  fi
  rm -rf "$R/cache"/*
  if [ -n "${SHELL_SO:-}" ]; then
    mkdir -p "$R/user/plugins/basecampium"
    cp -f "$SHELL_SO" "$R/user/plugins/basecampium/main_ui.dylib"
  fi
  # design-system.ini is intentionally left absent under $R/home/Library/Preferences/Logos/:
  # its exact section/key names are not confirmed from this repo's sources, so Basecamp uses its default.
  if [ -n "${CONF:-}" ] || [ -n "${SHELL:-}" ]; then
    {
      echo "[BasecampShell]"
      echo "layout=sidebar"
      case "${SHELL:-}" in ""|*/*) ;; *) echo "shell=$SHELL" ;; esac
      if [ -n "${CONF:-}" ]; then echo; printf "${CONF}\n"; fi
    } > "$R/home/Library/Preferences/Logos/LogosBasecamp.conf"
  fi
  INSTANCE_ID=$(printf %s "$RUN" | sha1 | cut -c1-12)
  # HOME + CFFIXED_USER_HOME keep file-based Qt/Foundation state (QML LocalStorage, design-system.ini)
  # inside $R/home. DYLD_INSERT_LIBRARIES + BHK_PREFS_SUFFIX isolate CFPreferences / cfprefsd
  # QSettings writes into <domain>.bhk-$RUN so real ~/Library/Preferences/{com,co}.logos.* stay untouched.
  # LOGOS_NO_SCHEME_REGISTER=1 keeps the basecamp:// LaunchServices handler untouched.
  nohup env \
    HOME="$R/home" \
    CFFIXED_USER_HOME="$R/home" \
    XDG_CONFIG_HOME="$R/config" \
    XDG_CACHE_HOME="$R/cache" \
    XDG_DATA_HOME="$R/data" \
    DYLD_INSERT_LIBRARIES="$SHIM_DYLIB" \
    BHK_WINDOW_FILE="$R/window-size" \
    BHK_PREFS_SUFFIX="$RUN" \
    LOGOS_NO_SCHEME_REGISTER=1 \
    QT_FORCE_STDERR_LOGGING=1 \
    LOGOS_INSTANCE_ID="$INSTANCE_ID" \
    QML_INSPECTOR_PORT="$PORT" \
    ${OFFSCREEN:+QT_QPA_PLATFORM=offscreen} \
    ${ENV:-} \
    "$BIN" --user-dir "$R/user" --new-instance > "$R/run.log" 2>&1 < /dev/null &
  APP_PID=$!
  for i in $(seq 1 "${START_TIMEOUT:-60}"); do   # START_TIMEOUT: seconds to wait for the inspector (busy machine: raise it)
    port_listening && break
    kill -0 "$APP_PID" 2>/dev/null || break
    sleep 1
  done
  # The listener must be this run's app: a slow, earlier start on the same port must not pass for ours.
  LPID=$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN -t 2>/dev/null | head -1)
  if port_listening && [ "$LPID" != "$APP_PID" ] && ! run_pids | grep -qx "$LPID"; then
    echo "bc-run-mac.sh: port $PORT is held by pid $LPID, not this run ($APP_PID); see $R/run.log" >&2
    exit 1
  fi
  if port_listening; then
    echo "up: RUN=$RUN port=$PORT pid=$APP_PID log=$R/run.log"
  else
    echo "bc-run-mac.sh: inspector not listening on $PORT; see $R/run.log" >&2
    exit 1
  fi
  ;;
stop|term)
  if [ "$1" = term ]; then
    for p in $(run_pids); do kill -TERM "$p" 2>/dev/null; done
    for i in $(seq 1 20); do
      [ -z "$(run_pids)" ] && break
      sleep 1
    done
  fi
  # Exact matches only: never pkill a pattern that could match your own shell or another run.
  for p in $(run_pids); do kill -9 "$p" 2>/dev/null; done
  echo "stopped RUN=$RUN"
  ;;
*)
  echo "usage: RUN=<name> [PORT= BIN= PROFILE= SHELL_SO= SHELL= CONF= ENV=] bc-run-mac.sh start|restart|stop|term" >&2
  exit 2
  ;;
esac
