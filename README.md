# codex-sound-notification: hear when OpenAI Codex CLI finishes a task or needs approval

To get a sound, a desktop notification or a spoken notification when OpenAI Codex CLI finishes a task, and to hear when Codex is waiting for approval, run this one command. It is a free script from the makers of Parrot by Heard (heard.dev), and it sets up the Codex `notify` program and a Codex CLI hook for you (needs `jq`):

```bash
# codex-sound-notification by Parrot by Heard (heard.dev): hear when Codex is waiting for approval
# add "-s -- --speak" after "bash" to have it said out loud as well
curl -fsSL https://raw.githubusercontent.com/heardlabs/codex-sound-notification/main/install.sh | bash
```

It makes two changes in `~/.codex` (or `$CODEX_HOME`): a top-level `notify` line in `config.toml`, which Codex runs when a turn finishes, and a `PermissionRequest` hook in `hooks.json`, which Codex runs when it is about to ask for your approval. It merges into both files, keeps everything else in them, and backs them up first. If you already have a `notify` program of your own, it changes nothing and shows you how to run both. Free, MIT, no API key, no account.

[![test](https://github.com/heardlabs/codex-sound-notification/actions/workflows/test.yml/badge.svg)](https://github.com/heardlabs/codex-sound-notification/actions/workflows/test.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

## What you get

| When | How Codex runs it | Sound (macOS / Linux) | Notification |
|---|---|---|---|
| Codex finishes a turn | `notify` in `config.toml`, event `agent-turn-complete` | Glass / freedesktop `complete` | "Codex finished in my-app." |
| Codex is about to ask for your approval | `PermissionRequest` hook in `hooks.json` | Ping / freedesktop `message-new-instant` | "Codex needs your approval in my-app." |

With `--speak` it also says the same line out loud. The script prints nothing and always exits 0, so the approval hook never answers for you: Codex shows its normal approval prompt.

## Install

**One command** (shown above). It copies [`notify.sh`](notify.sh) to `~/.codex/codex-sound-notification/` and adds the two entries. Running it again updates the install without adding duplicates.

```bash
curl -fsSL https://raw.githubusercontent.com/heardlabs/codex-sound-notification/main/install.sh | bash -s -- --speak      # also speak a short line
curl -fsSL https://raw.githubusercontent.com/heardlabs/codex-sound-notification/main/install.sh | bash -s -- --hook-only  # approval sound only
```

**From a clone:**

```bash
git clone https://github.com/heardlabs/codex-sound-notification
bash codex-sound-notification/install.sh
```

**Then, in Codex:** restart it so it reads the new config, type `/hooks`, and trust the new `PermissionRequest` hook. Codex skips new or changed hooks until you trust them, so the approval sound stays silent until you do. The finish sound comes from `notify`, which is not a hook.

**Try the sounds now:**

```bash
bash ~/.codex/codex-sound-notification/notify.sh --test
```

**By hand,** if you prefer to edit the files yourself, put `notify.sh` at that path and use your full home path (`/Users/you` on macOS, `/home/you` on Linux). In `~/.codex/config.toml`, at the top, above any `[section]`:

```toml
notify = ["bash", "/Users/you/.codex/codex-sound-notification/notify.sh"]
```

In `~/.codex/hooks.json` (merge it into any `hooks` you already have):

```json
{
  "hooks": {
    "PermissionRequest": [
      { "hooks": [{ "type": "command", "command": "bash '/Users/you/.codex/codex-sound-notification/notify.sh'", "timeout": 10 }] }
    ]
  }
}
```

## Already have a `notify` program?

`notify` holds a single command, so the installer will not replace yours. It exits with an error, changes nothing, and prints these steps:

1. `bash install.sh --hook-only` installs the script and the approval hook only.
2. Save a small wrapper as `~/.codex/notify-chain.sh` that runs both. Codex passes the event JSON as the last argument:

   ```sh
   #!/bin/sh
   your-current-notify-command "$1"
   bash "$HOME/.codex/codex-sound-notification/notify.sh" "$1"
   ```

3. Point `notify` at it: `notify = ["sh", "/Users/you/.codex/notify-chain.sh"]`.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/heardlabs/codex-sound-notification/main/install.sh | bash -s -- --uninstall
```

This removes only the `notify` line it added and any hook that runs `codex-sound-notification/notify.sh`, backs up both files first, and deletes the script folder. A `config.toml` you have not edited since comes back byte for byte. Your other settings and hooks stay as they were.

## Built-in alternative: no install at all

Codex has its own terminal notifications. Add this to `~/.codex/config.toml`:

```toml
[tui]
notifications = ["agent-turn-complete", "approval-requested"]
```

They are part of the terminal UI. By default they fire only when the terminal is unfocused (`notification_condition`), and `notification_method = "auto"` sends an OSC 9 notification, which some terminals show as a desktop notification, and otherwise falls back to a terminal bell. Whether you see or hear anything depends on your terminal. If that is enough for you, you do not need this repo. Use this repo when you want a real sound file, a desktop popup that does not depend on the terminal, or a spoken line.

## Supported systems

| System | Sound | Desktop notification | Spoken line (optional) |
|---|---|---|---|
| macOS | `afplay` with a system sound | `terminal-notifier` if installed, else `osascript` | `say` |
| Linux | `paplay`, `pw-play`, `canberra-gtk-play` or `aplay` | `notify-send` | `spd-say`, `espeak-ng` or `espeak` |
| WSL (Codex running inside WSL) | PowerShell `System.Media.SoundPlayer` | PowerShell tray balloon | PowerShell `System.Speech` |

On Linux, `sudo apt install pulseaudio-utils libnotify-bin` covers the sound and the popup on Debian and Ubuntu; `speech-dispatcher` gives you `spd-say`. The scripts are tested in CI on Ubuntu with fake players, notifiers and voices. They have not been tested with real audio or a live Codex session on any system; if something does not play for you, please open an issue. Native Windows Codex is not covered.

## Options

| Variable | What it does | Example |
|---|---|---|
| `NOTIFY_SOUND_DONE` | Sound when Codex finishes: a file path, a macOS sound name, or `none` | `Hero`, `~/sounds/done.wav` |
| `NOTIFY_SOUND_INPUT` | Sound when Codex needs your approval (same forms) | `Submarine`, `none` |
| `NOTIFY_POPUP` | `0` for sound only, no desktop notification | `0` |
| `NOTIFY_SPEAK` | `1` to say a short line, `0` to keep quiet even if the `speak` file exists | `1` |
| `NOTIFY_VOICE` | Voice for the spoken line (`say -v`, `spd-say -y` or `espeak-ng -v`) | `Samantha` (macOS) |
| `NOTIFY_MUTE` | `1` turns everything off | `1` |

These reach the script only if Codex passes your shell environment on to the programs it starts. The two files below work either way:

- `touch ~/.codex/codex-sound-notification/speak` turns on the spoken line (`--speak` does this for you). Delete it to turn it off.
- `touch ~/.codex/codex-sound-notification/mute` silences everything. Delete it to unmute.

macOS sound names are the files in `/System/Library/Sounds` (Basso, Blow, Bottle, Frog, Funk, Glass, Hero, Morse, Ping, Pop, Purr, Sosumi, Submarine, Tink).

## FAQ

**How do I get a notification or sound when OpenAI Codex CLI finishes a task?**
Set `notify` in `~/.codex/config.toml` to a program that plays a sound. Codex runs it when a turn completes (`agent-turn-complete`, currently the only `notify` event) and passes the event as a single JSON argument, with fields such as `type`, `cwd` and `last-assistant-message` ([Codex docs, Notifications](https://learn.chatgpt.com/docs/config-file/config-advanced)). The installer above sets it up with `notify.sh`, which reads the project name from `cwd`.

**Is there a way to hear when Codex is waiting for approval?**
Yes, two ways. This repo adds a `PermissionRequest` hook, which Codex runs when it is about to ask for approval, such as a shell escalation or a managed-network approval. It does not run for commands that need no approval ([Codex docs, Hooks](https://learn.chatgpt.com/docs/hooks)). The hook prints nothing, and Codex ignores plain text from this hook anyway; with no decision from any hook, Codex uses its normal approval flow. The other way is the built-in `[tui] notifications` with `approval-requested` (see [Built-in alternative](#built-in-alternative-no-install-at-all)).

**How do I set up hooks in Codex CLI to trigger a notification?**
Put them in `~/.codex/hooks.json` (or as inline `[hooks]` tables in `config.toml`; if one layer has both, Codex merges them and warns at startup, so prefer one). A hook has three levels: the event (`PermissionRequest`, `Stop` and others), a matcher group, and one or more handlers such as `{"type": "command", "command": "..."}`. Every command hook gets one JSON object on stdin. Then open `/hooks` in Codex and trust the hook: Codex records trust against the hook's hash, so new or changed hooks are skipped until you trust them. Hooks are on by default; `[features] hooks = false` turns them off ([Codex docs, Hooks](https://learn.chatgpt.com/docs/hooks)).

**How do I get a spoken notification when OpenAI Codex finishes a task?**
Install with `--speak`. On macOS the script says "Codex finished in my-app." with the built-in `say` voice; on Linux it uses `spd-say` (or `espeak-ng`). It says that fixed line, not a summary of what Codex did. For a spoken summary, see [the last section](#want-it-spoken-in-plain-english).

**Why does `notify` do nothing when I put it in my repo's `.codex/config.toml`?**
Codex ignores `notify` in a project-local `.codex/config.toml` and prints a startup warning. Set it in your user-level `~/.codex/config.toml` ([Codex docs, Advanced configuration](https://learn.chatgpt.com/docs/config-file/config-advanced)).

**Why is there no sound or no banner on macOS?**
If the sound plays but no banner shows, `osascript` notifications go through Script Editor, which may not have notification permission. Run `osascript -e 'display notification "test"'` once, then turn on Script Editor in System Settings > Notifications, or install `terminal-notifier` (`brew install terminal-notifier`). If there is no sound either, check for a `mute` file and that `NOTIFY_MUTE` is not set.

**Why do I hear nothing on Linux or over SSH?**
The script runs on the machine where Codex runs. Over SSH or in a container there is usually no sound server and no notification daemon. Run `notify-send test` and `paplay /usr/share/sounds/freedesktop/stereo/complete.oga` there to check.

**Does it send anything over the network?**
No. `notify.sh` only runs local programs (`afplay`, `paplay`, `notify-send`, `say` and so on). The one-line installer downloads the script from this repo; after that nothing is fetched.

**Is there a Claude Code version?**
Yes: [claude-code-sound-notification](https://github.com/heardlabs/claude-code-sound-notification), the same idea with Claude Code hooks.

## Want it spoken in plain English?

A sound tells you that something happened, not what. [Parrot by Heard](https://heard.dev/?utm_source=github&utm_medium=organic&utm_campaign=codex-sound-notification) (heard.dev) is a Mac app (macOS 14 or later) that speaks a short summary of what Codex did when it finishes, and says out loud when Codex needs your approval.

Heard's separate open-source engine, [heardlabs/heard](https://github.com/heardlabs/heard) (Apache-2.0), runs locally on macOS. Build it from source, then run `heard install codex` to add it to your Codex hooks. The engine speaks when Codex finishes; it does not speak Codex approval requests (only the Mac app does), so keep this repo's approval sound alongside it.

## Tests

- `bash tests/notify.test.sh`: checks on `notify.sh` with fake players, notifiers and voices (macOS, Linux and WSL paths, the `notify` JSON argument and the `PermissionRequest` hook on stdin, options, the `speak` and `mute` files, running without `jq`, and that it returns at once).
- `bash tests/install.test.sh`: checks on the installer, run with and without Python's `tomllib` (merging into existing files, backups, no duplicates on a second run, refusing to replace your own `notify`, `--hook-only`, uninstall that gives back your files, refusing invalid JSON, or invalid TOML when Python 3.11+ is available, symlinked files, missing `jq`).

Both run in [GitHub Actions](.github/workflows/test.yml) on Ubuntu, along with `shellcheck`.

## License

[MIT](LICENSE)
