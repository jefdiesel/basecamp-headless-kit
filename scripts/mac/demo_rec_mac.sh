#!/usr/bin/env bash
# Record a macOS Basecamp run as an mp4 by grabbing frames via the QML inspector's screenshot().
# Same interface and outputs as scripts/demo_rec.sh (<name>.t0, .times, .frames/, .ffconcat, .mp4).
#   demo_rec_mac.sh start <name> [ignored-geometry]   grab ~10 fps via rec.mjs (whole window)
#   demo_rec_mac.sh stop  <name>                      stop and encode <name>.mp4 in DEMO_OUT
# Because frames come from Qt directly, recording still works when the window is covered.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../_env.sh"
D=${DEMO_OUT:-$PWD}

case "${1:-}" in
start)
  N=$2
  rm -rf "$D/$N.frames"
  mkdir -p "$D/$N.frames"
  rm -f "$D/$N.stop" "$D/$N.times" "$D/$N.t0" "$D/$N.rec.log"
  node "$HERE/rec.mjs" "$D/$N" > "$D/$N.rec.log" 2>&1 < /dev/null &
  RPID=$!
  echo "$RPID" > "$D/$N.pid"
  # Wait until rec.mjs writes <name>.t0 so demo.sh can read the recording's clock immediately.
  for i in $(seq 1 200); do
    [ -s "$D/$N.t0" ] && break
    kill -0 "$RPID" 2>/dev/null || break
    sleep 0.05
  done
  if [ ! -s "$D/$N.t0" ]; then
    echo "demo_rec_mac.sh: recorder failed to start (see $D/$N.rec.log)" >&2
    [ -f "$D/$N.rec.log" ] && cat "$D/$N.rec.log" >&2
    exit 1
  fi
  echo "recording $N (inspector screenshot)"
  ;;
stop)
  N=$2
  touch "$D/$N.stop"
  if [ -f "$D/$N.pid" ]; then
    RPID=$(cat "$D/$N.pid")
    for i in $(seq 1 50); do
      kill -0 "$RPID" 2>/dev/null || break
      sleep 0.1
    done
    kill "$RPID" 2>/dev/null || true
  fi
  END=$(now_ns)
  if [ ! -s "$D/$N.times" ]; then
    echo "demo_rec_mac.sh: no frames captured for $N (see $D/$N.rec.log)" >&2
    exit 1
  fi
  # ffconcat list: frame k lasts until frame k+1 was taken (the last one until stop); the first starts at t0.
  python3 - "$D/$N" "$END" <<'PY'
import sys
base, end = sys.argv[1], int(sys.argv[2])
t0 = int(open(base + ".t0").read())
rows = [tuple(map(int, l.split())) for l in open(base + ".times") if l.strip()]
out = ["ffconcat version 1.0"]
for k, (i, t) in enumerate(rows):
    start = t0 if k == 0 else t
    nxt = rows[k + 1][1] if k + 1 < len(rows) else end
    dur = max(0.001, (nxt - start) / 1e9)
    out += [f"file '{base}.frames/{i:06d}.png'", f"duration {dur:.4f}"]
out.append(f"file '{base}.frames/{rows[-1][0]:06d}.png'")
open(base + ".ffconcat", "w").write("\n".join(out) + "\n")
PY
  "${DEMO_FFMPEG:-ffmpeg}" -v error -y -f concat -safe 0 -i "$D/$N.ffconcat" \
    -vf "fps=10,scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p" \
    -c:v libx264 -crf 22 -preset veryfast "$D/$N.mp4"
  frames=$(wc -l < "$D/$N.times" | tr -d ' ')
  dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$D/$N.mp4")
  wall=$(echo "scale=1; ($END - $(cat "$D/$N.t0")) / 1000000000" | bc)
  echo "$D/$N.mp4: $frames frames, $dur s, wall $wall s"
  ;;
*)
  echo "usage: demo_rec_mac.sh start|stop <name>" >&2
  exit 2
  ;;
esac
