# Grantch

[日本語](README.md) | English

Grantch is a local-first macOS approval surface for AI coding agents. Claude Code, Codex CLI and Devin `PermissionRequest` events and Antigravity CLI `PreToolUse` events are forwarded through a user-only Unix socket and answered from a notch-aligned macOS panel.

The interface follows your macOS language: Japanese, or English. Requires macOS 15 or later. The repository, the command-line tools, and the internal identifiers use the project name `grantch`.

## Install

1. Download `Grantch-<version>-macos-universal.dmg` from [Releases](https://github.com/nishiyuki0501-wanto/grantch/releases), open it, and drag Grantch to Applications. A zip with the same app is also available.
2. Open Grantch. It lives in the notch and has no Dock icon.
3. Install the CLI hooks:

   ```sh
   /Applications/Grantch.app/Contents/MacOS/grantch-config install
   ```

   The installer configures only the CLIs you have run at least once (`~/.claude`, `~/.codex`, `~/.gemini`, `~/.config/devin`). Run it again after installing another one.

4. Restart any running Claude Code, Codex CLI, Antigravity CLI, and Devin CLI or Desktop sessions. Codex asks you to review and trust the new hook on its next launch.
5. Add the app to **System Settings → General → Login Items** so it is running after a restart. It does not add itself. While it is not running, Claude Code, Codex and Devin use their own prompts and Antigravity requests are denied.

To update: quit the app (right-click the notch → Quit Grantch), replace the app, open it, run the install command again so the copied bridge matches the app, and restart the CLIs.

Read [SECURITY.en.md](SECURITY.en.md) for what it does and does not protect against.

## What works

- Native SwiftUI/AppKit `NSPanel` that stays visible across Spaces and full-screen apps
- Notch-aware hover target that is wider than the physical cutout, expands under the pointer, and can be pinned open with one click. It stays within the menu bar's height, so it never takes clicks from the app below (a browser's tab strip, for example)
- A shape that follows the display: the shell is cut for that Mac's own notch, and a Mac or external display without one gets a small tab at the top edge and a panel with no cutout
- Original voxel-inspired block pattern with risk-colored tiles and pixel status indicators
- Support for `PermissionRequest` in Claude Code, Codex CLI and [local Devin CLI and Desktop sessions](#devin-approvals)
- Antigravity CLI (`agy`) command/file-change approval via its camelCase `PreToolUse` contract; allow or deny, with the app as the only gate when `agy` runs with `--dangerously-skip-permissions`
- Terminal-result, tool-completion, session-end, disconnect, and parent-exit reconciliation
- Live approval queue showing the source CLI, project, command, and risk for up to three pending requests. Shell tools show their command, with markers for a disabled sandbox, escalated permissions, or a different working directory; known built-in file, web, and search tools show their name and target; every other tool, including MCP tools, shows its whole input. The agent's own description is never shown in place of the input, only in the hover text, labeled as such
- Line breaks, control characters, bidirectional and invisible characters, and unusual spaces are shown as visible markers, and long runs of spaces are counted, so nothing in a command can be hidden
- Decision buttons that ignore clicks for half a second after a request appears or moves, so a stray click cannot approve it
- Allow once, deny, deny-and-stop (Claude Code), and allow for the session when Claude Code suggests a rule; the button shows the exact rule it grants, such as `Bash(git:*)`
- Unattended auto-approval for stepping away: 15 minutes, 1 hour, or 3 hours from the notch panel or its context menu, applying to every CLI the app gates
- Local rule-based risk labels for destructive shell, Git, database, credential, deploy, and network operations, piping or downloading into a shell, and edits to agent, hook, SSH, Git hook, or shell startup files; hover over the label for the reasons
- Five-minute expiry, after which the request goes back to the CLI, and first-decision-wins semantics
- A red `ERROR` badge when the socket cannot be opened, instead of an idle-looking notch
- Fail-safe fallback: if the app is unavailable or the bridge rejects input, Claude Code, Codex and Devin fall back to their native permission UI, and Antigravity requests are denied (it has no prompt left to fall back to under `--dangerously-skip-permissions`)
- Socket at `~/Library/Application Support/Grantch/run/grantch.sock`, with directory mode `0700` and socket mode `0600`

Not implemented: Cursor support, persistence, a hook installation UI, Touch ID, terminal focus, and launch at login.

## Auto-approval

Pin the notch open (or right-click it) and choose Auto-approve with a duration to answer every request with allow-once until the timer runs out. It covers every connected agent, including Devin. It also approves high and critical risk requests, including destructive operations. The notch wears a red `AUTO` badge with the remaining time and count while the mode is on, and the panel offers `+15 min` and `Off`. The panel lists what was let through. The record stays after the window ends so the run can be read back, until the next window starts or you press Clear. The total is always counted; the 30 most recent entries are kept and the latest four shown.

The window is in-memory only. Quitting or restarting the app always returns to the normal asking state and clears the record.

## Build from source

```sh
swift build
swift run Grantch
```

`swift run` shows the Japanese interface; the English translation and localized app name are added when `scripts/package.sh` assembles the app bundle.

The built bridge is `.build/debug/grantch-hook`. Install it and merge the Hook configuration safely with:

```sh
swift run grantch-config install .build/debug/grantch-hook
```

The installer adds handlers to `~/.claude/settings.json`, `~/.codex/hooks.json`, `~/.gemini/config/hooks.json` and `~/.config/devin/config.json` when their configuration directories exist. Claude, Codex and Devin use permission, completion and session-end handlers. Antigravity uses a named `grantch-approval` PreToolUse hook. It does not overwrite other hooks, writes through symlinked settings files, and keeps each file's permissions. Before its first change to an existing file in a run it saves a private (`0600`) timestamped backup beside the settings path. The file is rewritten as pretty-printed JSON with sorted keys. Its messages follow your macOS language; `GRANTCH_LANG=ja` or `GRANTCH_LANG=en` overrides that. Restart your CLI or Devin Desktop after installation. Codex validates newly added local hooks, so review and trust the hook when Codex asks on the next normal launch.

To remove only the matching handlers:

```sh
swift run grantch-config uninstall
```

## Manual bridge check

With the app running:

```sh
echo '{"session_id":"demo","cwd":"/tmp/grantch-demo","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"npm test"}}' | .build/debug/grantch-hook
```

Choosing an action in the panel prints the CLI's structured Hook response. With the app stopped, the same command prints `{}`, confirming native-approval fallback. The Antigravity bridge is separate; with the app stopped it prints an explicit denial instead:

```sh
echo '{"conversationId":"demo","workspacePaths":["/tmp/grantch-demo"],"stepIdx":1,"toolCall":{"name":"run_command","args":{"CommandLine":"npm test","Cwd":"/tmp/grantch-demo"}}}' | .build/debug/grantch-hook --source antigravity
```

## Devin approvals

Grantch shows requests from local Devin CLI and Devin Desktop sessions when Devin asks for a decision. Actions already allowed by Devin and actions running in Devin Cloud are outside this integration. Start a new session after installation. Run `/hooks` in Devin CLI to look for the `PermissionRequest` handler from `~/.config/devin/config.json` with `--source devin`.

Devin also loads Claude Code hooks by default. Grantch ignores the imported copy so the same request appears only once. Your `read_config_from` and `permissions` settings stay intact. See Devin’s [hook configuration](https://docs.devin.ai/cli/extensibility/hooks/overview) and [PermissionRequest event](https://docs.devin.ai/cli/extensibility/hooks/lifecycle-hooks#permissionrequest).

This example simulates an approval without running `npm test`. Allow returns `approve` and Deny returns `block` in the top-level `decision` field. When the app is offline or the request expires, the bridge returns `{}` to leave the decision to Devin.

```sh
echo '{"session_id":"demo","prompt_id":"turn-1","hook_event_name":"PermissionRequest","tool_name":"exec","tool_input":{"command":"npm test","shell_id":"main"}}' | DEVIN_PROJECT_DIR=/tmp/grantch-demo .build/debug/grantch-hook --source devin
```

## Tests

```sh
swift test
swift build -c release
python3 Tests/Integration/config_test.py
python3 Tests/Integration/devin_test.py
python3 Tests/Integration/localization_test.py
```

The installer and Devin tests use an isolated home (`GRANTCH_CONFIG_HOME`) and leave your real settings untouched. The Devin test uses a private socket to check approval, denial, fallback and completion events. The localization test checks that every Japanese interface string has an English translation with matching format specifiers.

The current Hook contracts are documented in the official [Claude Code Hooks reference](https://code.claude.com/docs/en/hooks#permissionrequest-decision-control), [Codex configuration schema](https://github.com/openai/codex/blob/main/codex-rs/core/config.schema.json), and Antigravity's [Hooks documentation](https://www.agy.dev/docs/hooks/).

## Antigravity and terminal synchronization

Antigravity exposes synchronous `PreToolUse`, not a dedicated permission-request event. The app therefore gates `run_command`, `write_to_file`, `replace_file_content`, `multi_replace_file_content`, `ask_permission`, and MCP tools (`call_mcp_tool`, shown as `mcp server/tool arguments`), including operations Antigravity might otherwise allow automatically. Other tools, such as `view_file`, `read_url_content`, `manage_task`, and subagents, are not gated. It does not mirror an already-open Antigravity permission dialog.

Releasing the pre-tool gate is not the same as granting permission. On `agy 1.2.5`, a `decision: allow` response lets the step past the hook, and Antigravity then evaluates its own permission rules (`permissions.allow` in `~/.gemini/antigravity-cli/settings.json`, plus per-conversation grants) and stops on `Run this command?` in the terminal. No hook response field closes that gap: `permissionOverrides` replaces the resource string the CLI asks about rather than granting it, so `["command(echo)"]` only rewrites the prompt.

Start Antigravity as `agy --dangerously-skip-permissions` to let the app be the approval surface. Hooks still run under that flag and remain authoritative, so a denial blocks the step. Because the flag removes the terminal prompt, the app fails closed for Antigravity: an expired, cancelled, or undecidable request answers `decision: deny` rather than handing back. An empty `{}` response is read as a denial by Antigravity too, so it is never used there.

The shared `~/.gemini/config/hooks.json` customization location is also loaded by other Antigravity interfaces, so the deny-when-undecided rule applies there too.

Claude terminal hook decisions and correlated tool results dismiss the queue. Claude, Codex and Devin also send completion and session lifecycle events. These only dismiss requests. Matching uses session, turn (`prompt_id` for Devin) and tool-call identifiers when available. A command-only match is accepted only for a single pending candidate. Hook disconnect, parent exit, and expiry also remove stale requests. If a CLI keeps its hook alive and emits no decision event, cleanup occurs when the tool result/completion is available rather than necessarily at the exact terminal keypress.

## Debug log

If the app does not appear for a request, first check whether the CLI called the hook at all:

```sh
touch ~/Library/Application\ Support/Grantch/debug-hook-log
```

The bridge then appends each invocation to `~/Library/Application Support/Grantch/log/hook.log`. The log contains command text and file paths, so remove the flag file and the log when you are done.

## Uninstall

```sh
/Applications/Grantch.app/Contents/MacOS/grantch-config uninstall
```

This removes only the app's handlers and the copied bridge. Then quit the app (right-click the notch → Quit Grantch), delete it from Applications, remove it from Login Items, and optionally delete `~/Library/Application Support/Grantch`. Backups the installer made sit next to each settings file as `*.grantch-backup-*`. Codex identifies trusted hooks partly by position, so hooks you added after ours in `~/.codex/hooks.json` may need to be trusted again.

## Releasing

Releases are built locally, signed with a Developer ID, notarized, and uploaded as a draft GitHub release with a disk image and a zip. One-time setup stores notarization credentials in the keychain:

```sh
xcrun notarytool store-credentials grantch-notary --apple-id <apple-id> --team-id <team-id>
```

For each release, add a `## [x.y.z] - YYYY-MM-DD` section to both [CHANGELOG.md](CHANGELOG.md) and [CHANGELOG.en.md](CHANGELOG.en.md), push `main`, then run:

```sh
SIGN_IDENTITY="Developer ID Application: <name> (<team-id>)" NOTARY_PROFILE=grantch-notary scripts/release.sh x.y.z
```

The script refuses to run on a dirty or unpushed tree, runs the tests, builds a universal app, strips debug symbols, signs, notarizes and staples the app and the disk image, and creates a draft release with both files and their SHA-256. Publishing the draft on GitHub creates the `vx.y.z` tag. `scripts/package.sh x.y.z` alone builds an ad-hoc signed app, disk image, and zip for local testing.

## License

[MIT](LICENSE)
