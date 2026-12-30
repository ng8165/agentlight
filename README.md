# AgentLight

AgentLight is a traffic light for your coding agents. It sits in the macOS menu bar with one light for each Claude Code or Codex session, so you can see at a glance which ones are waiting for you, still working, or done.

| Light | Meaning |
| --- | --- |
| Red | The session is waiting for your input. |
| Yellow | The session is running. |
| Green | The session is finished or idle. |
| Blinking green | The session finished and you have not looked at it yet. |
| Gray outline | No sessions are connected. |

Lights stay in the order the sessions started. In **Settings…**, choose how they are arranged:

- **Row:** shows up to five lights. Hover over a light to see its session's name.
- **Ring:** shows up to eight lights, clockwise from the top, and takes the same space however many there are. Hover over it to see every session's name.

You can also set the space between lights to **Tight**, **Normal**, or **Wide**. The ring stays the same size, so wider spacing makes its lights smaller.

If there are more sessions than lights, a count such as `+2` appears beside them. Sessions waiting for you are always shown, and finished ones you have already looked at are hidden first.

A light blinks until you look at the finished session. A thread in the Claude desktop app blinks for as long as Claude shows it as unread, even if you marked it unread yourself. For Codex and terminal sessions, it means opening AgentLight and closing it again.

In **Settings…**, choose how unread lights stand out: a double blink, a slow blink, a pop, a pulse, or a hollow light that does not move. Each choice shows how much CPU it typically uses. If you choose **Off**, unread lights look like any other. With Reduce Motion on, lights are dimmed instead of moving.

Click the lights to see every session with its name, folder, tool, state, and last update. Sessions waiting for you come first. The name is the thread's name in Claude or Codex; sessions without one, such as Claude Code in a terminal, are listed by folder. Hover over a session to see its full name and path.

Click a session to open it in the Claude or Codex desktop app. If it is running somewhere else, such as a terminal or VS Code, clicking copies its tool, session id, and working directory instead, which helps you find the right window. You can also right-click any session and choose **Copy Details**.

AgentLight runs entirely on your Mac. Its server accepts connections only from the same computer, and sessions are kept in memory, not saved to disk. To show thread names and know which threads are unread, it reads the Claude app's own files in `~/Library/Application Support/Claude`: each thread's ids, name, and last opened time in `claude-code-sessions`, and the list of unread threads in `Local Storage`. It uses nothing else in them and never changes them. These formats are undocumented, so a Claude update may change them. If the unread list cannot be read, a light blinks until you open its thread.

For Codex, AgentLight reads thread names from `~/.codex/session_index.jsonl`. When you click a Codex session, it also reads the first line of that chat's file in `~/.codex/sessions` to see whether it was started in the desktop app.

## Install

You need macOS 13 or later and Python 3. If `python3 --version` does not work in Terminal, run `xcode-select --install` to get it.

1. Download `AgentLight.zip` from the [latest release](https://github.com/ng8165/agentlight/releases/latest) and open it to unzip the app.
2. Move AgentLight to your **Applications** folder.
3. Open AgentLight. macOS blocks it the first time, because the app is not notarized by Apple.
4. Open **System Settings > Privacy & Security**, scroll down to the message about AgentLight, and click **Open Anyway**. You only need to do this once for each version you download.

The menu bar shows a gray outline until you connect an agent.

If you would rather build the app yourself, see [Build from source](#build-from-source).

To open AgentLight whenever you log in, click its lights in the menu bar, then **Settings…**, and turn on **Open at login**.

## Connect Claude Code

1. Open [`examples/claude-settings.json`](examples/claude-settings.json).
2. Merge its `hooks` object into `~/.claude/settings.json` to cover all projects, or into `.claude/settings.json` inside one project. Keep any settings and hooks you already have.
3. Start a new Claude Code session. It appears in AgentLight as running.

A session whose reply has ended still counts as running while its background agents work. Background shell commands do not count, since a dev server can run indefinitely.

If AgentLight is closed, the hooks do nothing and Claude Code carries on as normal.

## Connect Codex

This works for the Codex desktop app and the CLI.

1. Open [`examples/codex-hooks.json`](examples/codex-hooks.json).
2. Copy it to `~/.codex/hooks.json`. If you already have that file, merge the `hooks` objects and keep the hooks you have.
3. Codex does not run new hooks until you trust them. In the desktop app, review them in **Settings > Hooks**. In the CLI, type `/hooks`.
4. Start a new Codex session. It appears in AgentLight as running.

If your version of Codex does not support hooks, copy the `notify` line from [`examples/codex-config.toml`](examples/codex-config.toml) into `~/.codex/config.toml` instead. Codex then only reports when a turn finishes, so sessions never show as running. If it also reports a process id, a session that sends nothing for 45 seconds is shown as "possibly waiting" while that process is still running.

## Update or uninstall

To update, quit AgentLight, download the latest release, and replace the app in your Applications folder. This clears the list, and each session comes back when its agent sends the next event.

To uninstall, turn off **Open at login**, quit AgentLight, and delete it from your Applications folder. Then remove its entries from your Claude Code and Codex settings.

## Troubleshooting

- **A session does not appear:** check that AgentLight is in your Applications folder, since the example settings run the hooks from inside it. Then start a new session.
- **A session disappeared:** sessions are removed when Claude Code closes, or after an hour without an event.
- **Port 43999 is already in use:** quit AgentLight and reopen it on another port with `open --env AGENT_STATUS_PORT=44000 /Applications/AgentLight.app`. Then start your agents with `AGENT_STATUS_URL=http://127.0.0.1:44000/v1/events` in their environment.

## HTTP API

Any tool on your Mac can read or report sessions through AgentLight's local server at `http://127.0.0.1:43999`. Timestamps are Unix seconds.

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

Valid tools are `claude` and `codex`. Valid states are `running`, `awaiting_input`, `finished`, and `idle`.

`timestamp` and `process_id` are optional, and so are two more fields: `label`, the name shown in the list (the last part of `cwd` by default), and `event`, the hook event name. An event named `session_end` removes the session.

## Build from source

You need the Swift 6 toolchain, which is included with Xcode 16 or later. This builds AgentLight, installs it in `/Applications`, and opens it:

```sh
git clone https://github.com/ng8165/agentlight.git
cd agentlight
./scripts/build-app.sh --install
```

To update, run `git pull` and then the last command again.

## Development

```sh
swift build
swift test
python3 -m unittest discover -s hooks/tests

# Build dist/AgentLight.app without installing it:
./scripts/build-app.sh

# Build for Apple silicon and Intel, and create dist/AgentLight.zip:
./scripts/build-app.sh --zip

# Run the server without the menu bar app (quit the app first, since both use this port):
.build/debug/agent-status-daemon
```

- `Sources/AgentStatusCore`: the session store, status rules, and HTTP server.
- `Sources/AgentLightMenuBar`: the menu bar app, which runs the server itself.
- `Sources/AgentStatusDaemon`: the server as a standalone command.
- `hooks/agent-status-hook.py`: turns Claude Code and Codex events into AgentLight events. It has no dependencies beyond Python 3.
- `scripts/agent-status-codex-hook.sh`: the wrapper that Codex calls.
- `examples/`: settings to copy into Claude Code and Codex.

The app is signed ad hoc and is not notarized. The build script copies the hook scripts into the app.

To make a release, push a version tag such as `v0.1.0`. GitHub Actions runs the tests, builds the zip, and creates a draft release to review and publish.
