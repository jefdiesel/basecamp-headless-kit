#!/usr/bin/env bash
# Record a headless Basecamp window (on the private sway) as an mp4, by grabbing frames with grim.
#   demo_rec.sh start <name> [x,y wxh]   grab ~10 frames a second (default geometry: the resized window)
#   demo_rec.sh stop  <name>             stop and encode <name>.mp4 in DEMO_OUT
# Each frame's real capture time is logged, and the video shows every frame for exactly as long as it
# really lasted: grim doesn't keep a steady 10 fps (≈9.7 over three minutes, slower while the app
# restarts), and a fixed frame rate drifted 5.5 s from the events by the end of a 3-minute film.
# <name>.t0 is the recording's clock start (ns); demo.sh times its events from it.
set -u
. "$(dirname "$0")/_env.sh"
D=${DEMO_OUT:-$PWD}; X=${SWAY_DIR:-$HEADLESS_ROOT/headless-ui}/xdg
case "$1" in
start)
  N=$2; G=${3:-20,20 1280x800}; rm -rf "$D/$N.frames"; mkdir -p "$D/$N.frames"; rm -f "$D/$N.stop" "$D/$N.times"
  date +%s%N > "$D/$N.t0"
  ( i=0; while [ ! -e "$D/$N.stop" ]; do
      t=$(date +%s%N); f="$D/$N.frames/$(printf %06d $i).png"
      if env XDG_RUNTIME_DIR=$X WAYLAND_DISPLAY=wayland-1 grim -g "$G" -l 1 "$f" 2>/dev/null; then
        echo "$i $t" >> "$D/$N.times"; i=$((i+1))
      fi
      dt=$(( (100000000 - ($(date +%s%N) - t)) / 1000000 )); [ $dt -gt 0 ] && sleep 0.$(printf %03d $dt)
    done ) > /dev/null 2>&1 &
  echo $! > "$D/$N.pid"; echo "recording $N ($G)" ;;
stop)
  N=$2; touch "$D/$N.stop"; sleep 0.5; END=$(date +%s%N)
  # ffconcat list: frame k lasts until frame k+1 was taken (the last one until stop); the first starts at t0.
  python3 - "$D/$N" "$END" <<'PY'
import sys
base, end = sys.argv[1], int(sys.argv[2])
t0 = int(open(base + ".t0").read())
rows = [tuple(map(int, l.split())) for l in open(base + ".times")]
out = ["ffconcat version 1.0"]
for k, (i, t) in enumerate(rows):
    start = t0 if k == 0 else t
    nxt = rows[k + 1][1] if k + 1 < len(rows) else end
    out += [f"file '{base}.frames/{i:06d}.png'", f"duration {(nxt - start) / 1e9:.4f}"]
out.append(f"file '{base}.frames/{rows[-1][0]:06d}.png'")
open(base + ".ffconcat", "w").write("\n".join(out) + "\n")
PY
  ffmpeg -v error -y -f concat -safe 0 -i "$D/$N.ffconcat" -vf "fps=10,format=yuv420p" -c:v libx264 -crf 22 -preset veryfast "$D/$N.mp4"
  echo "$D/$N.mp4: $(wc -l < "$D/$N.times") frames, $(ffprobe -v error -show_entries format=duration -of csv=p=0 "$D/$N.mp4") s, wall $(echo "scale=1; ($END - $(cat "$D/$N.t0")) / 1000000000" | bc) s" ;;
esac
