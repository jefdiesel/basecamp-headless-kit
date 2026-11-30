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
