#!/usr/bin/env bash
# demo_rec.sh for a Basecamp on an X11 display (an Xvfb), local or on another machine over ssh.
# Same interface as demo_rec.sh; pick it with DEMO_REC=demo_rec_x11.sh.
#   demo_rec_x11.sh start <name>   start recording; writes <name>.t0 (local ns)
#   demo_rec_x11.sh stop  <name>   stop, fetch the clip, align its start to <name>.t0, write <name>.mp4
# Settings: DEMO_REC_HOST (ssh host; empty = this machine), DEMO_REC_DISPLAY (default :98),
# DEMO_REC_SIZE (default 1600x900).
# Use it when the app runs where the chain state is (a funded testbed), not on the private sway.
# ffmpeg x11grab stamps frames with wall-clock time (-copyts keeps it), so the first frame's real time
# is known exactly and the events stay in sync. The two machines' clocks must agree (check with
# `date +%s%N` on both; a few ms is fine).
set -u
. "$(dirname "$0")/_env.sh"
D=${DEMO_OUT:-$PWD}; R=/tmp/bhk-rec
H=${DEMO_REC_HOST:-}; DISP=${DEMO_REC_DISPLAY:-:98}; SIZE=${DEMO_REC_SIZE:-1600x900}
on() { if [ -n "$H" ]; then ssh "$H" "$1"; else bash -c "$1"; fi; }
case "$1" in
start)
  N=$2
  on "mkdir -p $R; rm -f $R/$N.mkv; nohup ffmpeg -v error -y -f x11grab -draw_mouse 0 -framerate 10 -video_size $SIZE -i $DISP+0,0 -copyts -c:v libx264 -preset ultrafast -crf 16 $R/$N.mkv > $R/$N.log 2>&1 < /dev/null & echo \$! > $R/$N.pid"
  sleep 1.0
  date +%s%N > "$D/$N.t0"
  echo "recording $N" ;;
stop)
  N=$2
  on "kill -INT \$(cat $R/$N.pid); for i in \$(seq 1 50); do kill -0 \$(cat $R/$N.pid) 2>/dev/null || break; sleep 0.2; done"
  if [ -n "$H" ]; then scp -q "$H:$R/$N.mkv" "$D/$N.raw.mkv"; else cp "$R/$N.mkv" "$D/$N.raw.mkv"; fi
  S=$(ffprobe -v error -show_entries stream=start_time -of csv=p=0 "$D/$N.raw.mkv")
  T0=$(cat "$D/$N.t0")
  # Seconds from t0 to the first frame (negative: recording began before t0, so trim that much).
  OFF=$(python3 -c "print(f'{float(\"$S\") - $T0/1e9:.3f}')")
  python3 - "$D/$N" "$OFF" <<'PY'
import sys, subprocess
base, off = sys.argv[1], float(sys.argv[2])
vf = "setpts=PTS-STARTPTS"
pre = []
if off < 0:
    pre = ["-ss", f"{-off:.3f}"]
elif off > 0:
    vf += f",tpad=start_duration={off:.3f}:start_mode=clone"
subprocess.run(["ffmpeg", "-v", "error", "-y"] + pre + ["-i", base + ".raw.mkv", "-vf", vf + ",fps=10,format=yuv420p",
                "-c:v", "libx264", "-crf", "20", "-preset", "veryfast", base + ".mp4"], check=True)
PY
  echo "$D/$N.mp4 (first frame at t0 $OFF s)" ;;
esac
