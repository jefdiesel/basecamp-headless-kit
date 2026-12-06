#!/usr/bin/env bash
# resize-mac.sh <RUN> <width> <height> — position at {20, 40} and resize ONLY that run's window
# (in points) by pid via System Events. Needs Accessibility permission for the app running this shell.
set -u
[ $# -ge 3 ] || { echo "usage: resize-mac.sh <RUN> <width-pt> <height-pt>" >&2; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../_env.sh"
RUN=$1 W=$2 H=$3
R=$HEADLESS_ROOT/headless-ui-runs/$RUN

caller_app() {
  case "${TERM_PROGRAM:-}" in
    Apple_Terminal) echo "Terminal" ;;
    iTerm.app)      echo "iTerm" ;;
    vscode)         echo "Visual Studio Code" ;;
    "")
      if [ -n "${SSH_CONNECTION:-}" ]; then echo "sshd-keygen-wrapper"
      else echo "the app running this shell (e.g. Terminal)"; fi ;;
    *) echo "$TERM_PROGRAM" ;;
  esac
}

pids=$(ps -axww -o pid=,args= | awk -v flag="--user-dir" -v dir="$R/user" '
  BEGIN { d = flag " " dir }
  {
    i = index($0, d)
    if (i > 0) {
      c = substr($0, i + length(d), 1)
      if (c == "" || c == " ") print $1
    }
  }')
[ -n "$pids" ] || { echo "resize-mac.sh: no running Basecamp found for RUN=$RUN" >&2; exit 1; }

run_osascript() {
  osascript - "$1" "$2" "$3" <<'APPLESCRIPT'
on run argv
  set targetPid to (item 1 of argv) as integer
  set w to (item 2 of argv) as integer
  set h to (item 3 of argv) as integer
  tell application "System Events"
    set p to first process whose unix id is targetPid
    if (count of windows of p) is 0 then
      error "no window for pid " & targetPid
    end if
    set position of window 1 of p to {20, 40}
    set size of window 1 of p to {w, h}
  end tell
end run
APPLESCRIPT
}

ok=1
for pid in $pids; do
  err=$(run_osascript "$pid" "$W" "$H" 2>&1)
  rc=$?
  if [ "$rc" -eq 0 ]; then
    echo "resized $RUN ($pid) to ${W}x${H} pt"
    ok=0
  else
    case "$err" in
      *"assistive"*|*"-1719"*|*"-25211"*|*"not allowed"*)
        echo "resize-mac.sh: enable $(caller_app) in System Settings → Privacy & Security → Accessibility" >&2 ;;
      *"-1743"*|*"Not authorized"*)
        echo "resize-mac.sh: enable $(caller_app) in System Settings → Privacy & Security → Automation (System Events) and Accessibility" >&2 ;;
      *)
        echo "resize-mac.sh: pid $pid: $err" >&2 ;;
    esac
  fi
done
exit $ok
