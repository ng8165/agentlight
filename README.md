# AgentLight

AgentLight is a local macOS menu bar traffic light for Claude Code and Codex CLI sessions. It shows one light per session, so you can see at a glance which one needs you, and lists each session with its project, tool, state, and last update.

## What is included

- `agent-status-daemon`: a localhost-only HTTP daemon with an in-memory session store.
- `AgentLightMenuBar`: an `NSStatusItem` app that starts the daemon and polls it once per second.
- `hooks/agent-status-hook.py`: a dependency-free Python hook adapter for Claude Code and Codex notification payloads.
- `examples/claude-settings.json`: Claude Code hook configuration for `SessionStart`, `UserPromptSubmit`, `PostToolUse`, `Notification`, `Stop`, `StopFailure`, `Interrupt`, and `SessionEnd`.
- `examples/codex-config.toml`: a conservative Codex notification example, marked version-sensitive.

The daemon listens only on `127.0.0.1:43999`. The state store expires sessions after one hour. For Codex, a session that has not reported for 45 seconds is shown as “possibly waiting” only when its event includes a live `process_id`; this avoids silently treating a dead session as a prompt.

## Build and run

Requirements: macOS 13+, Swift 6 toolchain, and Python 3 for the hook adapter.

```sh
swift build
swift test
python3 -m unittest discover -s hooks/tests

# Run the daemon by itself:
AGENT_STATUS_PORT=43999 .build/debug/agent-status-daemon

# Build a signed-for-local-use app bundle:
./scripts/build-app.sh
open dist/AgentLight.app
```

The app bundle is signed with an ad-hoc signature for local development. `LSUIElement` is set in `Info.plist`, so the app has no Dock icon.

To start AgentLight when you log in, click **Settings…** in its popover and turn on **Open at login**. macOS remembers the app's location, so turn the switch off and on again if you move the app.

## Claude Code setup

1. Replace `/absolute/path/to/agentlight` in `examples/claude-settings.json` with this repository's absolute path.
2. Merge the `hooks` object into `.claude/settings.json` for one project or `~/.claude/settings.json` for all projects. Do not overwrite unrelated settings.
3. Ensure the hook is executable:

   ```sh
   chmod +x hooks/agent-status-hook.py
   ```

`UserPromptSubmit` and `PostToolUse` turn a session back to running after you reply or approve a tool. `Interrupt` and `StopFailure` mark it finished when you stop a turn or it ends in an API error, because Claude Code does not send `Stop` then. If you installed an earlier version of the example, add the entries you are missing.

A session whose reply has ended still counts as running while its background agents work. Background shell commands do not count, since a dev server can run indefinitely.

Claude hook JSON is read from stdin. The adapter extracts `session_id` and `cwd`, sends the event to the daemon, and exits successfully if AgentLight is not running so it never blocks Claude Code.

## Codex CLI setup

Codex's `notify` and experimental hooks have changed across CLI versions, and the currently available official documentation does not define a stable payload/config reference. Confirm the installed version with `codex --version` and inspect its supported configuration before enabling the example.

When supported, copy the `notify` array from `examples/codex-config.toml` into `~/.codex/config.toml`. The included wrapper sets `AGENT_STATUS_TOOL=codex` before invoking the shared adapter. Codex appends the event JSON as the last argument, and the adapter takes the event name from its `type` field and the session id from `thread-id`, so one entry covers every event the CLI emits. Codex has only one `notify` slot: if yours is already in use, do not overwrite it; point it at a script that calls both commands. The adapter accepts both hyphenated and underscored event names.

If Codex emits a process id, the daemon uses it for the stale-session heuristic. If it does not, AgentLight will not guess that an old session is waiting.

## HTTP API

The daemon exposes these localhost endpoints. Timestamps are Unix seconds:

```text
GET  /v1/health
GET  /v1/sessions
POST /v1/events
DELETE /v1/sessions/:session_id
```

Example event:

```json
{
  "session_id": "session-123",
  "tool": "claude",
  "cwd": "/Users/me/src/project",
  "state": "awaiting_input",
  "timestamp": 1760000000,
  "process_id": 12345
}
```

Valid states are `running`, `awaiting_input`, `finished`, and `idle`. Awaiting input is red, running is yellow, and finished or idle is green. With no sessions, the menu bar shows a gray outline.

Lights stay in the order the sessions started. Choose in **Settings…** whether they are arranged in a row, or in a ring that starts at the top and goes clockwise and takes the same space however many sessions there are. Hovering over a light in the row shows its project; hovering over the ring lists them all. A row shows up to five lights and a ring up to eight, followed by a count such as `+2`; sessions awaiting input are always shown, and finished ones are hidden first.

Clicking a row copies the tool, session id, and working directory to the clipboard. This is the v1 fallback for terminal focus switching and gives enough information to find the relevant terminal manually.

## Project commands

- Install: no package install; use the Swift toolchain.
- Build: `swift build`
- Test: `swift test` and `python3 -m unittest discover -s hooks/tests`
- App bundle: `./scripts/build-app.sh`
