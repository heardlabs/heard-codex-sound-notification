#!/usr/bin/env bash
# Tests for install.sh: it must merge into config.toml and hooks.json, never overwrite,
# refuse to replace someone else's notify, back up first, be safe to run twice, and
# remove only its own entries on --uninstall.
#   bash tests/install.test.sh
# Variables such as rc are read inside the quoted conditions that check() evals.
# shellcheck disable=SC2034
set -u
here="$(cd "$(dirname "$0")" && pwd)"
install="$here/../install.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  ok   $1"; }
bad() { fail=$((fail+1)); echo "  FAIL $1"; [ -n "${2:-}" ] && echo "       $2"; }
check() { if eval "$2"; then ok "$1"; else bad "$1" "${3:-}"; fi; }

cfg="$work/codex"
h="$cfg/hooks.json"
t="$cfg/config.toml"
inst() { CODEX_HOME="$cfg" bash "$install" "$@" >"$work/out" 2>&1; }
q() { jq -r "$1" "$h"; }
has_tomllib=0; python3 -I -c 'import tomllib' 2>/dev/null && has_tomllib=1
tv() { python3 -I -c 'import sys, tomllib, json; print(json.dumps(tomllib.load(open(sys.argv[1], "rb")).get(sys.argv[2])))' "$t" "$1"; }
fresh() { rm -rf "$cfg"; mkdir -p "$cfg"; }

for variant in tomllib no-tomllib; do
if [ "$variant" = no-tomllib ]; then export CSN_TEST_NO_TOMLLIB=1; else unset CSN_TEST_NO_TOMLLIB; fi
[ "$variant" = tomllib ] && [ "$has_tomllib" = 0 ] && { echo "(python3 tomllib not found; skipping the tomllib pass)"; continue; }
echo "install.sh ($variant)"

# 1. fresh install, no files yet
fresh; inst; rc=$?
check "installs into an empty CODEX_HOME (exit 0)" '[ $rc -eq 0 ]' "$(cat "$work/out")"
check "config.toml gets a top-level notify that runs notify.sh with bash" \
  'grep -qx "notify = \[\"bash\", \"$cfg/codex-sound-notification/notify.sh\"\]" "$t"' "$(cat "$t")"
[ "$has_tomllib" = 1 ] && check "config.toml parses and notify is the array Codex expects" \
  '[ "$(tv notify)" = "[\"bash\", \"$cfg/codex-sound-notification/notify.sh\"]" ]' "$(cat "$t")"
check "hooks.json gets one PermissionRequest hook" '[ "$(q ".hooks.PermissionRequest | length")" = 1 ]' "$(cat "$h")"
check "the hook is a command hook that runs notify.sh" \
  '[ "$(q ".hooks.PermissionRequest[0].hooks[0].type")" = command ] && q ".hooks.PermissionRequest[0].hooks[0].command" | grep -q "codex-sound-notification/notify.sh"' "$(cat "$h")"
check "copies notify.sh into CODEX_HOME, executable" '[ -x "$cfg/codex-sound-notification/notify.sh" ]'
check "the installed hook command runs and prints nothing" \
  'c="$(q ".hooks.PermissionRequest[0].hooks[0].command")"; [ -z "$(echo "{}" | NOTIFY_MUTE=1 sh -c "$c")" ]'
check "tells you to trust the hook in /hooks" 'grep -q "/hooks" "$work/out"'

# 2. merge into existing files with other settings and hooks
fresh
cat > "$t" <<'T'
# my settings
model = "gpt-5"
approval_policy = "on-request"

[tui]
notifications = ["agent-turn-complete", "approval-requested"]

[mcp_servers.docs]
command = "docs-mcp"
T
cat > "$h" <<'J'
{
  "description": "mine",
  "hooks": {
    "PermissionRequest": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "my-policy.sh"}]}],
    "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "guard.sh"}]}]
  }
}
J
cp "$t" "$work/orig.toml"; cp "$h" "$work/orig.json"
inst; rc=$?
check "merges into existing files (exit 0)" '[ $rc -eq 0 ]' "$(cat "$work/out")"
check "keeps every original config.toml line, in order" '[ "$(grep -v -e "^notify = " -e "^# codex-sound-notification" "$t" | sed "1{/^$/d}")" = "$(cat "$work/orig.toml")" ]' "$(cat "$t")"
[ "$has_tomllib" = 1 ] && check "config.toml still parses, tables intact" \
  '[ "$(tv model)" = "\"gpt-5\"" ] && [ "$(tv tui)" = "{\"notifications\": [\"agent-turn-complete\", \"approval-requested\"]}" ]' "$(cat "$t")"
check "keeps the user's own hooks and description" \
  '[ "$(q .description)" = mine ] && [ "$(q ".hooks.PermissionRequest[0].hooks[0].command")" = my-policy.sh ] && [ "$(q ".hooks.PreToolUse[0].hooks[0].command")" = guard.sh ]' "$(cat "$h")"
check "appends its hook after the user's" '[ "$(q ".hooks.PermissionRequest | length")" = 2 ]' "$(cat "$h")"
bt="$(ls "$cfg"/config.toml.bak-* 2>/dev/null | head -n 1)"; bh="$(ls "$cfg"/hooks.json.bak-* 2>/dev/null | head -n 1)"
check "writes backups identical to the originals first" '[ -n "$bt" ] && cmp -s "$bt" "$work/orig.toml" && [ -n "$bh" ] && cmp -s "$bh" "$work/orig.json"'

# 3. running twice does not duplicate
inst
check "second install: still one notify line" '[ "$(grep -c "^notify = " "$t")" = 1 ]' "$(cat "$t")"
check "second install: still two PermissionRequest groups" '[ "$(q ".hooks.PermissionRequest | length")" = 2 ]' "$(cat "$h")"

# 4. a hand-added hook that runs our script elsewhere is kept on reinstall, removed on uninstall
jq --arg c "bash '$cfg/codex-sound-notification/notify.sh'" \
  '.hooks.Stop = [{"hooks":[{"type":"command","command":$c}]}] | .hooks.PostToolUse = [{"hooks":[{"type":"command","command":"echo codex-sound-notification/notify.sh is cool"}]}]' \
  "$h" > "$work/x" && cat "$work/x" > "$h"
inst
check "reinstall keeps a hand-added Stop hook that runs our script" '[ "$(q ".hooks.Stop | length")" = 1 ]' "$(cat "$h")"
inst --uninstall; rc=$?
check "uninstall exits 0" '[ $rc -eq 0 ]' "$(cat "$work/out")"
check "uninstall gives back config.toml byte for byte" 'cmp -s "$t" "$work/orig.toml"' "$(diff "$work/orig.toml" "$t")"
check "uninstall removes the hand-added Stop hook too" '[ "$(q ".hooks.Stop")" = null ]' "$(cat "$h")"
check "uninstall keeps an unrelated command that mentions the path" '[ "$(q ".hooks.PostToolUse | length")" = 1 ]' "$(cat "$h")"
jq 'del(.hooks.PostToolUse)' "$h" > "$work/x" && cat "$work/x" > "$h"
check "uninstall gives back the user's hooks exactly" '[ "$(jq -S . "$h")" = "$(jq -S . "$work/orig.json")" ]' "$(jq -c . "$h")"
check "uninstall removes the script folder" '[ ! -e "$cfg/codex-sound-notification" ]'

# 5. uninstall with nothing installed changes nothing
before_t="$(cat "$t")"; before_h="$(cat "$h")"; inst --uninstall; rc=$?
check "uninstall with nothing installed exits 0 and changes nothing" '[ $rc -eq 0 ] && [ "$(cat "$t")" = "$before_t" ] && [ "$(cat "$h")" = "$before_h" ]'

# 6. an existing notify of the user's own: refuse, change nothing, explain chaining
fresh
printf 'model = "gpt-5"\nnotify = ["python3", "/home/me/notify.py"]\n\n[tui]\nnotifications = true\n' > "$t"
cp "$t" "$work/own.toml"
inst; rc=$?
check "refuses when config.toml has its own notify (non-zero exit)" '[ $rc -ne 0 ]' "$(cat "$work/out")"
check "leaves config.toml untouched" 'cmp -s "$t" "$work/own.toml"'
check "writes no hooks.json, no script, no backup" '[ ! -e "$h" ] && [ ! -e "$cfg/codex-sound-notification" ] && [ -z "$(ls "$cfg" | grep bak)" ]' "$(ls -A "$cfg")"
check "explains how to chain the two" 'grep -q "notify-chain.sh" "$work/out" && grep -q -- "--hook-only" "$work/out"' "$(cat "$work/out")"
check "leaves no temp files" '[ "$(ls -A "$cfg")" = config.toml ]' "$(ls -A "$cfg")"
printf '"notify" = ["x"]\n' > "$t"; inst; rc=$?
check "also spots a quoted \"notify\" key" '[ $rc -ne 0 ]' "$(cat "$work/out")"
printf 'notify = [\n  "x",\n  "y",\n]\n' > "$t"; inst; rc=$?
check "also spots a multi-line notify array" '[ $rc -ne 0 ]' "$(cat "$work/out")"

# 7. a notify key inside a table is not the top-level notify
fresh; printf '[some_table]\nnotify = "unrelated"\n' > "$t"; cp "$t" "$work/tbl.toml"
inst; rc=$?
check "a notify key inside a [table] does not block the install" '[ $rc -eq 0 ] && [ "$(grep -c "^notify = \[\"bash\"" "$t")" = 1 ]' "$(cat "$work/out")"
[ "$has_tomllib" = 1 ] && check "and the table keeps its own notify" '[ "$(tv some_table)" = "{\"notify\": \"unrelated\"}" ]' "$(cat "$t")"
inst --uninstall
check "uninstall gives that file back exactly" 'cmp -s "$t" "$work/tbl.toml"' "$(cat "$t")"

# 8. --hook-only: approval hook only, notify left alone
fresh; cp "$work/own.toml" "$t"
inst --hook-only; rc=$?
check "--hook-only installs next to the user's own notify" '[ $rc -eq 0 ] && cmp -s "$t" "$work/own.toml" && [ "$(q ".hooks.PermissionRequest | length")" = 1 ]' "$(cat "$work/out")"
inst --uninstall
check "--hook-only uninstall leaves the user's notify alone" 'cmp -s "$t" "$work/own.toml" && [ "$(q ".hooks.PermissionRequest")" = null ]' "$(cat "$h")"

# 9. an empty config.toml and an empty hooks.json are fine
fresh; : > "$t"; : > "$h"
inst; rc=$?
check "empty files are treated as empty config" '[ $rc -eq 0 ] && [ "$(grep -c "^notify = " "$t")" = 1 ] && [ "$(q ".hooks.PermissionRequest | length")" = 1 ]' "$(cat "$work/out")"

# 10. invalid files are never touched
fresh; echo '{"hooks": {' > "$h"; cp "$h" "$work/broken"
inst; rc=$?
check "refuses invalid hooks.json without changing it" '[ $rc -ne 0 ] && cmp -s "$h" "$work/broken" && [ ! -e "$t" ]' "$(cat "$work/out")"
check "a refused install does not copy the script either" '[ ! -e "$cfg/codex-sound-notification" ]'
echo '{"hooks": {"PermissionRequest": "oops"}}' > "$h"; cp "$h" "$work/odd"
inst; rc=$?
check "refuses a hooks section with an unexpected shape" '[ $rc -ne 0 ] && cmp -s "$h" "$work/odd"' "$(cat "$work/out")"
if [ "$variant" = tomllib ]; then
  fresh; printf 'model = "gpt-5\n[tui\n' > "$t"; cp "$t" "$work/bad.toml"
  inst; rc=$?
  check "refuses invalid config.toml without changing it" '[ $rc -ne 0 ] && cmp -s "$t" "$work/bad.toml" && [ ! -e "$h" ]' "$(cat "$work/out")"
fi

# 11. symlinked files stay symlinks
fresh; mkdir -p "$work/dotfiles"; printf 'model = "gpt-5"\n' > "$work/dotfiles/config.toml"; echo '{}' > "$work/dotfiles/hooks.json"
ln -s "$work/dotfiles/config.toml" "$t"; ln -s "$work/dotfiles/hooks.json" "$h"
inst
check "symlinked config.toml and hooks.json stay symlinks and the targets change" \
  '[ -L "$t" ] && [ -L "$h" ] && grep -q "^notify = " "$work/dotfiles/config.toml" && [ "$(jq ".hooks.PermissionRequest | length" "$work/dotfiles/hooks.json")" = 1 ]'
rm -rf "$work/dotfiles"

# 12. hooks turned off in config.toml: install, but say so
if [ "$variant" = tomllib ]; then
  fresh; printf '[features]\nhooks = false\n' > "$t"
  inst
  check "warns when [features] hooks = false" 'grep -q "hooks are turned off" "$work/out"' "$(cat "$work/out")"
fi

# 13. --speak turns on the spoken line, and a reinstall keeps that choice
fresh; inst --speak
check "--speak leaves a speak file next to the script" '[ -e "$cfg/codex-sound-notification/speak" ]'
inst
check "a reinstall keeps the speak file" '[ -e "$cfg/codex-sound-notification/speak" ]'
done
unset CSN_TEST_NO_TOMLLIB

# 14. no jq: clear message, nothing changed
echo "install.sh (no jq)"
nojq="$work/nojq"; mkdir -p "$nojq"
for b in bash cat sed dirname date cp mkdir; do ln -s "$(command -v "$b")" "$nojq/$b"; done
fresh; printf 'model = "gpt-5"\n' > "$t"
CODEX_HOME="$cfg" PATH="$nojq" bash "$install" >"$work/out" 2>&1; rc=$?
check "without jq it stops with an install hint" '[ $rc -ne 0 ] && grep -q "jq is needed" "$work/out" && [ "$(cat "$t")" = "model = \"gpt-5\"" ] && [ ! -e "$h" ]' "$(cat "$work/out")"

echo; echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
