# Sourced by the kit's shell scripts. Reads KEY=VALUE lines from the kit's config file
# (default ~/.config/basecamp-headless-kit/env, or $BASECAMP_HEADLESS_CONFIG) and exports each key
# that isn't already set, so the environment always wins over the file.
_bhk_cfg=${BASECAMP_HEADLESS_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/basecamp-headless-kit/env}
if [ -f "$_bhk_cfg" ]; then
  while IFS= read -r _bhk_line || [ -n "$_bhk_line" ]; do
    case "$_bhk_line" in ''|'#'*) continue ;; esac
    _bhk_key=${_bhk_line%%=*}; _bhk_val=${_bhk_line#*=}
    case "$_bhk_key" in *[!A-Za-z0-9_]*|'') continue ;; esac
    if [ -z "${!_bhk_key+x}" ]; then export "$_bhk_key=$_bhk_val"; fi
  done < "$_bhk_cfg"
fi
: "${HEADLESS_ROOT:=${TMPDIR:-/tmp}/basecamp-headless}"; export HEADLESS_ROOT
unset _bhk_cfg _bhk_line _bhk_key _bhk_val

# Portable helpers: macOS lacks GNU date %N and sha1sum.
case "$(date +%s%N 2>/dev/null)" in
  *[!0-9]*|'') now_ns() { python3 -c 'import time; print(time.time_ns())'; } ;;
  *)           now_ns() { date +%s%N; } ;;
esac
if command -v sha1sum >/dev/null 2>&1; then
  sha1() { sha1sum "$@" | awk '{print $1}'; }
else
  sha1() { shasum -a 1 "$@" | awk '{print $1}'; }
fi

# ffmpeg with drawtext (captions, state-strip time stamps). Homebrew's plain `ffmpeg` is built without
# it; `brew install ffmpeg-full` (keg-only) has it. DEMO_FFMPEG wins; exported for the Python helpers.
pick_ffmpeg() {
  if [ -z "${DEMO_FFMPEG:-}" ]; then
    DEMO_FFMPEG=ffmpeg
    if ! ffmpeg -hide_banner -filters 2>/dev/null | grep -q ' drawtext '; then
      local pre; pre=$(brew --prefix ffmpeg-full 2>/dev/null)
      [ -n "$pre" ] && [ -x "$pre/bin/ffmpeg" ] && DEMO_FFMPEG=$pre/bin/ffmpeg
    fi
  fi
  export DEMO_FFMPEG
  "$DEMO_FFMPEG" -hide_banner -filters 2>/dev/null | grep -q ' drawtext ' && return 0
  echo "this ffmpeg ($DEMO_FFMPEG) has no drawtext filter (needed for captions): on macOS run 'brew install ffmpeg-full', or set DEMO_FFMPEG" >&2
  return 1
}
