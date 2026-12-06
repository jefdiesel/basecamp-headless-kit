#!/usr/bin/env bash
# state-strip.sh <video> <x> <y> <w> <h> [out.png] [fps]
# One crop of a screen region per second (default), time-stamped and tiled, to check that a
# state-bearing element (status chip, banner, button label) shows an acceptable state in EVERY
# frame of a film, not only in the few frames a contact sheet samples.
# Coordinates are in the video's pixels (a demo.sh film is the window size, e.g. 1280x800).
set -euo pipefail
. "$(dirname "$0")/_env.sh"; pick_ffmpeg
v=$1; x=$2; y=$3; w=$4; h=$5; out=${6:-${v%.*}.strip.png}; fps=${7:-1}
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
"$DEMO_FFMPEG" -v error -y -i "$v" -vf "fps=$fps,crop=$w:$h:$x:$y,pad=$w:$((h+14)):0:14,drawtext=text='%{pts\:hms}':x=2:y=1:fontsize=12:fontcolor=yellow" "$d/c%04d.png"
n=$(ls "$d" | wc -l); cols=$(( 1800 / w )); [ "$cols" -lt 1 ] && cols=1; rows=$(( (n + cols - 1) / cols ))
"$DEMO_FFMPEG" -v error -y -pattern_type glob -i "$d/c*.png" -vf "tile=${cols}x${rows}" "$out"
echo "$out ($n frames, ${cols}x${rows})"
