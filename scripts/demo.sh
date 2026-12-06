#!/usr/bin/env bash
# Film a scripted walkthrough of a headless Basecamp run: record, drive, then burn in captions, a
# cursor that moves between the things it uses, and a ring on every click.
#   demo.sh <script.demo> <name>   (env: QML_INSPECTOR_PORT, LOGOS_INSPECTOR_FRAMEWORK, DEMO_OUT=<dir>)
#   Writes <name>.mp4 (raw), <name>.events (timeline) and <name>.final.mp4 to DEMO_OUT.
# Script lines:
#   cap <text>                show a caption (empty text hides it); a signpost, read not heard
#                             (spoken too only with DEMO_SPEAK_CAPS=1)
#   say <text>                narration, spoken with DEMO_NARRATE=1, no caption
#   open <module>             move to the app's sidebar icon and click it (else Applications → its tile)
#   point <objectName>        move the cursor there, no click (to show something)
#   tap <objectName>          move there and click (ringed)
#   type <objectName> <text>  move to the field, click it, type the text letter by letter
#   typefile <objectName> <file>  like type, but the text is read from a file (a password: never in the
#                             script, the log or the events; a password field shows only dots)
#   tapxy <x> <y> <ui.mjs step>   move to window x,y and click there (ringed), doing the step (for a native
#                             widget with no objectName, e.g. a tab's ×)
#   run <shell command>       run something mid-film (e.g. restart the app); its wait is cut out
#   do <ui.mjs step>          any ui.mjs step, not shown (eval:, on:, keys:, …)
#   wait <ms>
# DEMO_NARRATE=1: every cap/say line is voiced first (Kokoro, offline; DEMO_VOICE, default af_heart), each
# on-screen step waits until the line before it has been spoken, and the voice is mixed into the final clip.
set -u
. "$(dirname "$0")/_env.sh"
S=$(cd "$(dirname "$0")" && pwd); D=${DEMO_OUT:-$PWD}
SCRIPT=$1; N=$2; EV="$D/$N.events"; : > "$EV"
FONT=${DEMO_FONT:-$(fc-match -f "%{file}" "sans:bold")}   # caption font
GLIDE=0.9          # the encoder animates the move over 0.8 s; the click lands just after
now() { echo "scale=2; ($(date +%s%N) - $T0) / 1000000000" | bc; }
ui() { node "$S/ui.mjs" "$@" 2>&1; }
visible() { [ "$(ui "on:$1::visible" | tail -1)" = "true" ]; }
# The item's centre in window coordinates. A click reports its own widget's coordinates, which are
# offset by the sidebar and tab strip; mapToGlobal is the window frame on Wayland.
centre() {
  local pos; pos=$(ui "on:$1::JSON.stringify(this.mapToGlobal(width/2,height/2))" | tail -1 | tr -d '\\')
  X=$(echo "$pos" | grep -o '"x":-\?[0-9.]*' | cut -d: -f2); Y=$(echo "$pos" | grep -o '"y":-\?[0-9.]*' | cut -d: -f2)
  [ -n "$X" ] && [ -n "$Y" ]
}
move() { centre "$1" || { echo "can't find $1" >&2; return 1; }; echo "move $(now) $X $Y" >> "$EV"; sleep $GLIDE; }
click() { move "$1" || return 1; ui "obj:$1" > /dev/null; echo "tap $(now) $X $Y" >> "$EV"; }
NARRATE=${DEMO_NARRATE:-0}; VC="$D/voice-cache"; PY=${DEMO_PYTHON:-${DEMO_TTS_DIR:-$HOME/.local/share/kokoro}/.venv/bin/python}   # a python with kokoro_onnx + numpy
declare -A DUR; SPEAK_END=0
if [ "$NARRATE" = 1 ]; then   # voice every line before filming, so the run knows how long each one is
  while IFS= read -r line || [ -n "$line" ]; do
    c=${line%% *}; t=${line#* }; [ "$c" = "$line" ] && t=""
    speakable=say; [ "${DEMO_SPEAK_CAPS:-0}" = 1 ] && speakable="cap say"
    case " $speakable " in *" $c "*) [ -n "$t" ] && DUR["$t"]=$("$PY" "$S/demo_voice.py" synth "$VC" "$t" 2>/dev/null | tail -1) ;; esac
  done < "$SCRIPT"
  echo "voiced ${#DUR[@]} lines" >&2
fi
speak() { local d=${DUR["$1"]:-0}; SPEAK_END=$(echo "$(now) + $d + 0.35" | bc); }
hush() { local left; left=$(echo "$SPEAK_END - $(now)" | bc); [ "$(echo "$left > 0" | bc)" = 1 ] && sleep "$left"; return 0; }
"$S/${DEMO_REC:-demo_rec.sh}" start "$N" >/dev/null; T0=$(cat "$D/$N.t0"); sleep 0.6   # events share the recording's clock
while IFS= read -r line || [ -n "$line" ]; do
  cmd=${line%% *}; arg=${line#* }; [ "$cmd" = "$line" ] && arg=""
  case "$cmd" in
    cap)   hush; echo "cap $(now) $arg" >> "$EV"; [ -n "$arg" ] && speak "$arg" ;;
    say)   hush; echo "say $(now) $arg" >> "$EV"; speak "$arg" ;;
    point) hush; move "$arg" ;;
    tap)   hush; click "$arg" ;;
    open)  hush; if visible "sidebar.app.$arg"; then click "sidebar.app.$arg"
           else click sidebar.section.1 && sleep 1.2 && click "appManager.app.$arg"; fi ;;
    type)  hush; f=${arg%% *}; text=${arg#* }; [ "$f" = "$arg" ] && text=""
           click "$f" || continue
           steps=(); pre=""
           for ((k = 0; k < ${#text}; k++)); do
             pre+=${text:k:1}; esc=${pre//\\/\\\\}; esc=${esc//\'/\\\'}
             steps+=("on:$f::(this.text='$esc','x')" "wait:70")
           done
           [ ${#steps[@]} -gt 0 ] && ui "${steps[@]}" > /dev/null ;;
    typefile) hush; f=${arg%% *}; file=${arg#* }
           click "$f" || continue
           secret=$(cat "$file"); steps=(); pre=""
           for ((k = 0; k < ${#secret}; k++)); do
             pre+=${secret:k:1}; esc=${pre//\\/\\\\}; esc=${esc//\'/\\\'}
             steps+=("on:$f::(this.text='$esc','x')" "wait:90")
           done
           [ ${#steps[@]} -gt 0 ] && ui "${steps[@]}" > /dev/null; secret=""; pre=""; esc=""; steps=() ;;
    tapxy) hush; read -r tx ty step <<< "$arg"
           echo "move $(now) $tx $ty" >> "$EV"; sleep $GLIDE
           [ -n "$step" ] && ui "$step" > /dev/null; echo "tap $(now) $tx $ty" >> "$EV" ;;
    run)   hush; c0=$(now); bash -c "$arg" > /dev/null 2>&1 || echo "run failed: $arg" >&2
           echo "cut $c0 $(now)" >> "$EV" ;;   # the wait is cut from the video afterwards
    waitfor) for i in $(seq 1 120); do [ "$(ui "on:$arg" | tail -1)" = '"true"' ] && break; sleep 0.5; done ;;
    tapcmd) hush; sel=$(bash -c "$arg" 2>/dev/null); [ -n "$sel" ] && click "$sel" || echo "tapcmd found nothing: $arg" >&2 ;;
    pointcmd) hush; sel=$(bash -c "$arg" 2>/dev/null); [ -n "$sel" ] && move "$sel" || echo "pointcmd found nothing: $arg" >&2 ;;
    do)    ui "$arg" > /dev/null || echo "step failed: $arg" >&2 ;;
    wait)  sleep $(echo "scale=3; $arg/1000" | bc) ;;
    ''|'#'*) ;;
  esac
done < "$SCRIPT"
hush; sleep 0.8; echo "end $(now)" >> "$EV"
"$S/${DEMO_REC:-demo_rec.sh}" stop "$N" > /dev/null
python3 "$S/demo_cut.py" "$EV" "$D/$N.mp4" "$D/$N.cut.mp4" >&2
python3 "$S/demo_burn.py" "$EV" "$D/$N.cut.mp4" "$D/$N.final.mp4" "$FONT" "$S/demo_ring.png" "$S/demo_cursor.png"
if [ "$NARRATE" = 1 ]; then
  mv "$D/$N.final.mp4" "$D/$N.silent.mp4"
  "$PY" "$S/demo_voice.py" mix "$EV" "$D/$N.silent.mp4" "$D/$N.final.mp4" "$VC" >&2 && echo "$D/$N.final.mp4"
fi
