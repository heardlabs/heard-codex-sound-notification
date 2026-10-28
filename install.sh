#!/usr/bin/env bash
# Add (or remove) a sound and desktop notification for OpenAI Codex CLI: when a turn
# finishes (notify in config.toml) and when Codex waits for your approval (a
# PermissionRequest hook in hooks.json).
#
#   bash install.sh                 install, or update an earlier install
#   bash install.sh --hook-only     only the approval hook; leave notify in config.toml alone
#   bash install.sh --speak         also say a short line ("Codex finished in my-app")
#   bash install.sh --uninstall     remove only what this script added
#
# It merges into ~/.codex/config.toml and ~/.codex/hooks.json (or $CODEX_HOME) and never
# overwrites your other settings or hooks. If config.toml already has a notify program of
# your own, it changes nothing and tells you how to chain the two. Timestamped backups are
# written before every change. Docs: https://learn.chatgpt.com/docs/hooks
set -euo pipefail

raw="https://raw.githubusercontent.com/heardlabs/codex-sound-notification/main"
config_dir="${CODEX_HOME:-$HOME/.codex}"
toml="$config_dir/config.toml"
hooks="$config_dir/hooks.json"
dest="$config_dir/codex-sound-notification"
script="$dest/notify.sh"
marker="# codex-sound-notification: sound when a Codex turn finishes"
# One of our notify lines: notify = ["bash", "<anything>/codex-sound-notification/notify.sh"]
ours_toml='^[[:space:]]*notify[[:space:]]*=[[:space:]]*\[[[:space:]]*"bash"[[:space:]]*,[[:space:]]*"[^"]*codex-sound-notification/notify\.sh"[[:space:]]*\][[:space:]]*$'

mode="install"; hook_only=0; speak=0
for arg in "$@"; do
  case "$arg" in
    --uninstall) mode="uninstall" ;;
    --hook-only) hook_only=1 ;;
    --speak) speak=1 ;;
    -h|--help) sed -n '2,14p' "${BASH_SOURCE[0]:-$0}" 2>/dev/null || true; exit 0 ;;
    *) echo "install.sh: unknown option $arg" >&2; exit 64 ;;
  esac
done

if ! command -v jq >/dev/null 2>&1; then
  echo "install.sh: jq is needed to edit hooks.json safely." >&2
  echo "  macOS: brew install jq    Debian/Ubuntu: sudo apt install jq" >&2
  exit 69
fi

# Python 3.11+ ships a TOML parser (tomllib). When it is there, config.toml is parsed before
# and after the change; without it, simpler line checks are used.
py=""
if [ "${CSN_TEST_NO_TOMLLIB:-0}" != "1" ] && command -v python3 >/dev/null 2>&1 \
   && python3 -I -c 'import tomllib' >/dev/null 2>&1; then py="python3"; fi
toml_py() { # toml_py <file> <python expression on d> [arg]: exit 0 when the expression is true
  "$py" -I -c 'import sys, tomllib
d = tomllib.load(open(sys.argv[1], "rb"))
sys.exit(0 if eval(sys.argv[2]) else 1)' "$@" 2>/dev/null
}

# ---- hooks.json (jq) ----------------------------------------------------------------------

# jq: is this handler one of ours? Our command is always "bash <path>/codex-sound-notification/notify.sh",
# optionally quoted.
ours_def='def ours: ((.command? // "") | tostring | test("^bash +[\"'"'"']?[^\"'"'"']*codex-sound-notification/notify\\.sh[\"'"'"']?$"));'

# jq: remove our handlers from the events listed in $ev (all events when $ev is empty).
# Matcher groups and event lists are deleted only when removing our handler left them empty.
strip="$ours_def"'
  def group_has_ours: ((.hooks? // []) | type == "array") and any((.hooks? // [])[]; ours);
  if (.hooks | type) == "object" then
    .hooks |= with_entries(
      if (($ev | length) == 0 or (.key as $k | $ev | index($k)))
         and (.value | type) == "array" and any(.value[]; group_has_ours) then
        .value |= map(if group_has_ours then (.hooks |= map(select(ours | not))) | select(.hooks | length > 0) else . end)
        | select(.value | length > 0)
      else . end)
    | if .hooks == {} then del(.hooks) else . end
  else . end'

# A plain command hook: it prints nothing, so Codex keeps its normal approval prompt.
add='
  .hooks = (.hooks // {})
  | .hooks.PermissionRequest = ((.hooks.PermissionRequest // []) + [{"hooks": [{"type": "command", "command": $cmd, "timeout": 10}]}])'

hooks_has_ours() { [ -s "$hooks" ] && jq -e "$ours_def"' [.. | objects | select(has("command")) | select(ours)] | length > 0' "$hooks" >/dev/null 2>&1; }

check_hooks() {
  [ -s "$hooks" ] || return 0   # missing or empty: treated as {}
  if ! jq -e -s 'length == 1 and (.[0] | type) == "object"' "$hooks" >/dev/null 2>&1; then
    echo "install.sh: $hooks is not valid JSON. Fix it first; nothing was changed." >&2; exit 65
  fi
  if ! jq -e '(.hooks == null or (.hooks | type) == "object")
              and ((.hooks.PermissionRequest // []) | type) == "array"' "$hooks" >/dev/null 2>&1; then
    echo "install.sh: the \"hooks\" section of $hooks has an unexpected shape. Nothing was changed." >&2; exit 65
  fi
}

# hooks_tmp <jq args...>: run jq over hooks.json into a new temp file and print its name.
hooks_tmp() {
  local tmp ok=1; tmp="$(mktemp "$config_dir/.hooks.json.XXXXXX")"
  if [ -s "$hooks" ]; then jq "$@" "$hooks" > "$tmp" || ok=0; else echo '{}' | jq "$@" > "$tmp" || ok=0; fi
  if [ "$ok" = 0 ] || ! jq -e -s 'length == 1 and (.[0] | type) == "object"' "$tmp" >/dev/null 2>&1; then
    rm -f "$tmp"; echo "install.sh: jq failed; $hooks was not changed." >&2; return 1
  fi
  echo "$tmp"
}

# ---- config.toml (line edits, checked with tomllib when available) -------------------------

check_toml() {
  [ -s "$toml" ] || return 0
  if [ -n "$py" ] && ! toml_py "$toml" 'True'; then
    echo "install.sh: $toml is not valid TOML. Fix it first; nothing was changed." >&2; exit 65
  fi
  [ -n "$py" ] || echo "Note: Python 3.11+ not found, so $toml was not checked as TOML before editing."
}

toml_has_ours() { [ -s "$toml" ] && grep -Eq "$ours_toml" "$toml"; }

# strip_toml <in> <out>: drop our marker comment, our notify line and the one blank line
# we put after it. Everything else is copied byte for byte.
strip_toml() {
  if [ -s "$1" ]; then
    # Pass the pattern through the environment: awk -v would rewrite its backslashes.
    RE="$ours_toml" MARKER="$marker" awk '
      BEGIN { re = ENVIRON["RE"]; marker = ENVIRON["MARKER"] }
      skip_blank && $0 == "" { skip_blank = 0; next }
      { skip_blank = 0 }
      $0 == marker { next }
      $0 ~ re { skip_blank = 1; next }
      { print }' "$1" > "$2"
  else
    : > "$2"
  fi
}

# Does this file set a top-level notify key (one that is not ours, since ours was stripped)?
toml_has_notify() {
  [ -s "$1" ] || return 1
  if [ -n "$py" ]; then toml_py "$1" '"notify" in d'; return; fi
  # Without tomllib: any notify key before the first [table] header counts.
  awk '/^[[:space:]]*\[/ { exit 1 }
       /^[[:space:]]*("notify"|'"'"'notify'"'"'|notify)[[:space:]]*=/ { found = 1; exit 0 }
       END { exit found ? 0 : 1 }' "$1"
}

# toml_tmp <add 0|1>: build the new config.toml in a temp file, check it, print its name.
toml_tmp() {
  local tmp stripped; tmp="$(mktemp "$config_dir/.config.toml.XXXXXX")"; stripped="$tmp.stripped"
  strip_toml "$toml" "$stripped"
  if [ "$1" = 1 ]; then
    { printf '%s\nnotify = ["bash", "%s"]\n' "$marker" "$script"
      [ -s "$stripped" ] && printf '\n'
      cat "$stripped"; } > "$tmp"
  else
    cat "$stripped" > "$tmp"
  fi
  rm -f "$stripped"
  local ok=1
  if [ -n "$py" ]; then
    if [ "$1" = 1 ]; then toml_py "$tmp" "d.get('notify') == ['bash', sys.argv[3]]" "$script" || ok=0
    else toml_py "$tmp" 'True' || ok=0; fi
  elif [ "$1" = 1 ]; then
    [ "$(grep -Ec "$ours_toml" "$tmp")" = 1 ] || ok=0
  fi
  if [ "$ok" = 0 ]; then
    rm -f "$tmp"; echo "install.sh: the edited config.toml did not check out; $toml was not changed." >&2; return 1
  fi
  echo "$tmp"
}

# ---- shared ---------------------------------------------------------------------------------

backup() { # backup <file>
  [ -f "$1" ] || return 0
  local b; b="$1.bak-$(date +%Y%m%d-%H%M%S)"
  [ -e "$b" ] && b="$b-$$"
  cp -p "$1" "$b"
  echo "Backed up $1 to $b"
}

# commit <tmp> <file>: copy the checked temp file into place (cat keeps a symlinked file and
# its permissions intact), after a backup.
commit() { backup "$2"; cat "$1" > "$2"; rm -f "$1"; }

if [ "$mode" = "uninstall" ]; then
  [ -d "$config_dir" ] || { echo "Nothing to remove: $config_dir does not exist."; exit 0; }
  check_hooks; check_toml
  changed=0
  if hooks_has_ours; then
    t="$(hooks_tmp --argjson ev '[]' "$strip")" || exit 70
    commit "$t" "$hooks"; changed=1
    echo "Removed the approval hook from $hooks. Your other hooks are untouched."
  fi
  if toml_has_ours; then
    t="$(toml_tmp 0)" || exit 70
    commit "$t" "$toml"; changed=1
    echo "Removed the notify line from $toml. The rest of the file is untouched."
  fi
  [ "$changed" = 1 ] || echo "No codex-sound-notification entries found in $config_dir."
  rm -rf "$dest"
  exit 0
fi

mkdir -p "$config_dir"
check_hooks; check_toml
case "$dest" in *"'"*|*'"'*|*\\*) echo "install.sh: the path $dest contains a quote or backslash; set CODEX_HOME to a simpler path." >&2; exit 64 ;; esac

# 1. A notify program of your own wins: change nothing and explain how to chain the two.
if [ "$hook_only" = 0 ] && [ -s "$toml" ]; then
  probe="$(mktemp "$config_dir/.config.toml.XXXXXX")"
  strip_toml "$toml" "$probe"
  if toml_has_notify "$probe"; then
    rm -f "$probe"
    cat >&2 <<EOF
install.sh: $toml already sets notify, and notify holds a single command, so it was left
alone. Nothing was changed.

To keep yours and add the sound, chain them with a small wrapper:

  1. Install the script and the approval hook only:
       bash install.sh --hook-only
  2. Save this as $config_dir/notify-chain.sh, putting your current notify command on the
     first line (Codex passes the event JSON as the last argument, "\$1" here):
       #!/bin/sh
       your-current-notify-command "\$1"
       bash '$script' "\$1"
  3. Point notify at the wrapper in $toml:
       notify = ["sh", "$config_dir/notify-chain.sh"]
EOF
    exit 78
  fi
  rm -f "$probe"
fi

# 2. Put notify.sh somewhere stable, so it keeps working if this folder is deleted.
mkdir -p "$dest"
src="${BASH_SOURCE[0]:-}"
if [ -n "$src" ] && [ -f "$src" ] && [ -f "$(dirname "$src")/notify.sh" ]; then
  cp "$(dirname "$src")/notify.sh" "$script.new"
else
  curl -fsSL "$raw/notify.sh" -o "$script.new"
fi
mv "$script.new" "$script"
chmod +x "$script"
[ "$speak" = 1 ] && touch "$dest/speak"

# 3. Build both files in temp files and check them before either one is replaced.
cmd="bash '$script'"
ht="$(hooks_tmp --argjson ev '["PermissionRequest"]' --arg cmd "$cmd" "$strip | $add")" || exit 70
tt=""
if [ "$hook_only" = 0 ]; then
  tt="$(toml_tmp 1)" || { rm -f "$ht"; exit 70; }
fi
commit "$ht" "$hooks"
echo "Added a PermissionRequest hook (Codex needs your approval) to $hooks."
if [ -s "$toml" ] && { { [ -n "$py" ] && toml_py "$toml" '"hooks" in d'; } || grep -Eq '^[[:space:]]*\[+[[:space:]]*hooks([.[:space:]]|\])' "$toml"; }; then
  echo "Note: $toml also has inline [hooks]; Codex merges both and warns at startup. You can move them into $hooks."
fi
if [ -n "$tt" ]; then
  commit "$tt" "$toml"
  echo "Added notify (Codex finished a turn) to the top of $toml."
fi
if [ -n "$py" ] && [ -s "$toml" ] && toml_py "$toml" "d.get('features', {}).get('hooks') is False or d.get('features', {}).get('codex_hooks') is False"; then
  echo "Note: hooks are turned off under [features] in $toml, so the approval sound will not play until you turn them on."
fi
cat <<EOF

Next: restart Codex so it reads the new config, then type /hooks and trust the new
PermissionRequest hook. Codex skips new or changed hooks until you trust them.

Try the sounds now:   bash '$script' --test
Mute for a while:     touch '$dest/mute'   (rm it to unmute)
Spoken line on/off:   touch '$dest/speak'  /  rm '$dest/speak'
Uninstall:            curl -fsSL $raw/install.sh | bash -s -- --uninstall
EOF
