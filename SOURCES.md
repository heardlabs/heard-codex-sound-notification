# Sources

Every statement this repo makes about how Codex behaves comes from OpenAI's own documentation, fetched on 2026-10-27. If Codex changes, these pages win over this repo; please open an issue.

## https://learn.chatgpt.com/docs/config-file/config-advanced

- "Notifications": `notify` runs an external program "whenever Codex emits supported events (currently only `agent-turn-complete`)". Example: `notify = ["python3", "/path/to/notify.py"]`.
- The program "receives a single JSON argument" (the example reads `sys.argv[1]`). Common fields: `type`, `thread-id`, `turn-id`, `cwd`, `input-messages`, `last-assistant-message`.
- "notify vs tui.notifications": `tui.notifications` is built into the TUI and can filter by event type (for example `agent-turn-complete` and `approval-requested`). `tui.notification_method` is `auto`, `osc9` or `bel`; `tui.notification_condition` is unfocused or `always`. In `auto` mode Codex prefers OSC 9 and falls back to BEL.
- Codex ignores `notify` in a project-local `.codex/config.toml` and prints a startup warning; set it in user-level `~/.codex/config.toml`.
- "Config and state locations": Codex stores local state under `CODEX_HOME` (defaults to `~/.codex`), including `config.toml`.
- "Hooks": hooks load from `hooks.json` or inline `[hooks]` tables; `~/.codex/hooks.json` is one of the listed locations; user-level hooks do not depend on project trust.

## https://learn.chatgpt.com/docs/config-file/config-reference

- `notify`: `array<string>`, "Command invoked for notifications; receives a JSON payload from Codex."
- `tui.notifications`: `boolean | array<string>`, "Enable TUI notifications; optionally restrict to specific event types."
- `tui.notification_condition`: `unfocused | always`, defaults to `unfocused`. `tui.notification_method`: `auto | osc9 | bel`, default `auto`.
- `hooks.<Event>` lists `PermissionRequest` among the hook events. `hooks.<Event>[].hooks[].async`: run a command hook in the background, default `false`.
- `features.hooks`: enable lifecycle hooks from `hooks.json` or inline `[hooks]`; `features.codex_hooks` is a deprecated alias.

## https://learn.chatgpt.com/docs/hooks

- "Non-managed hooks must be reviewed and trusted before they run." Trust is recorded against the hook's hash, "so new or changed hooks are marked for review and skipped until trusted". `/hooks` in the CLI reviews and trusts them.
- If one layer has both `hooks.json` and inline `[hooks]`, Codex merges them and warns at startup ("Prefer one representation per layer").
- `~/.codex/hooks.json` is a hook location. Shape: event, matcher group, handlers (`{"type": "command", "command": ...}`). `timeout` is in seconds (600 by default for most hooks). `matcher` is optional in the examples (UserPromptSubmit and Stop groups have none).
- "Every command hook receives one JSON object on stdin", with `session_id`, `transcript_path`, `cwd`, `hook_event_name`, `model`.
- `PermissionRequest` "runs when Codex is about to ask for approval, such as a shell escalation or managed-network approval"; it "doesn't run for commands that don't need approval". Extra fields: `turn_id`, `tool_name`, `tool_input`. "Plain text on stdout is ignored." "If no matching hook decides, Codex uses the normal approval flow."
- "Hooks are enabled by default"; `[features] hooks = false` turns them off.

## Not from Codex docs

- TOML rule that a key placed above the first `[table]` header is top-level: TOML specification (toml.io), not Codex.
- Heard engine: `heardlabs/heard` README (`heard install codex`, open-source engine on macOS) and `heard/adapters/codex.py`, which registers `Stop`, `PreToolUse` and `PostToolUse` only, not `PermissionRequest`.
- Sound, popup and speech commands (`afplay`, `say`, `paplay`, `notify-send`, `spd-say` and so on) mirror [claude-code-sound-notification](https://github.com/heardlabs/claude-code-sound-notification).

## Not verified

- No live Codex session was run. Whether `notify` and the hook fire in the Codex desktop app or IDE extension is not covered by these pages and is not claimed.
- Whether Codex passes your shell environment variables to `notify` and hook programs is not stated; the README offers the `speak` and `mute` files for that reason.
