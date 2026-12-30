"""End-to-end tests: run the hook scripts as Claude Code and Codex do, and capture what they post."""

import http.server
import json
import os
import subprocess
import threading
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HOOK = str(ROOT / "hooks" / "agent-status-hook.py")
CODEX_WRAPPER = str(ROOT / "scripts" / "agent-status-codex-hook.sh")


class CaptureHandler(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        self.server.events.append(json.loads(body))
        self.send_response(202)
        self.end_headers()

    def log_message(self, *args):
        pass


class HookTests(unittest.TestCase):
    def setUp(self):
        self.server = http.server.HTTPServer(("127.0.0.1", 0), CaptureHandler)
        self.server.events = []
        thread = threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": 0.01})
        thread.start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(thread.join)
        self.addCleanup(self.server.shutdown)

    def run_hook(self, *command, stdin=""):
        env = {k: v for k, v in os.environ.items() if not k.startswith("AGENT_STATUS_")}
        env["AGENT_STATUS_URL"] = f"http://127.0.0.1:{self.server.server_port}/v1/events"
        result = subprocess.run(command, input=stdin, text=True, capture_output=True, env=env, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        # Claude Code adds UserPromptSubmit output to the conversation, so hooks must stay silent.
        self.assertEqual(result.stdout, "")
        events, self.server.events = self.server.events, []
        return events

    def test_claude_event_is_read_from_stdin(self):
        [event] = self.run_hook(HOOK, "notification", stdin='{"session_id": "s1", "cwd": "/tmp/project"}')
        self.assertEqual(event["session_id"], "s1")
        self.assertEqual(event["tool"], "claude")
        self.assertEqual(event["label"], "project")
        self.assertEqual(event["state"], "awaiting_input")

    def test_codex_event_is_read_from_the_last_argument(self):
        payload = json.dumps({"type": "agent-turn-complete", "thread-id": "t1", "cwd": "/tmp/project"})
        for arguments in (["agent-turn-complete", payload], [payload]):
            with self.subTest(arguments=arguments):
                [event] = self.run_hook(CODEX_WRAPPER, *arguments)
                self.assertEqual(event["session_id"], "t1")
                self.assertEqual(event["tool"], "codex")
                self.assertEqual(event["cwd"], "/tmp/project")
                self.assertEqual(event["state"], "finished")

    def test_codex_payload_type_wins_over_the_configured_event(self):
        payload = json.dumps({"type": "approval-requested", "thread-id": "t1", "cwd": "/tmp/project"})
        [event] = self.run_hook(CODEX_WRAPPER, "agent-turn-complete", payload)
        self.assertEqual(event["state"], "awaiting_input")

    def test_stop_keeps_running_only_while_background_agents_work(self):
        cases = [
            ([], "finished"),
            ([{"type": "subagent", "status": "running"}], "running"),
            ([{"type": "shell", "status": "running"}, {"type": "workflow", "status": "running"}], "running"),
            ([{"type": "shell", "status": "running"}], "finished"),
            (None, "finished"),
        ]
        for tasks, expected in cases:
            with self.subTest(tasks=tasks):
                payload = json.dumps({"session_id": "s1", "cwd": "/tmp/project", "background_tasks": tasks})
                [event] = self.run_hook(HOOK, "stop", stdin=payload)
                self.assertEqual(event["state"], expected)

    def test_unusable_input_is_ignored(self):
        for stdin in ("", "not json", "[]", "{}"):
            with self.subTest(stdin=stdin):
                self.assertEqual(self.run_hook(HOOK, "stop", stdin=stdin), [])

    def test_example_settings_follow_a_session_through_its_states(self):
        hooks = json.loads((ROOT / "examples" / "claude-settings.json").read_text())["hooks"]

        def fire(name):
            command = hooks[name][0]["hooks"][0]["command"].replace("/Applications/AgentLight.app/Contents/Resources", str(ROOT))
            # The path may contain spaces, so split off only the interpreter and the event argument.
            interpreter, rest = command.split(" ", 1)
            self.assertEqual(interpreter, "python3")
            [event] = self.run_hook(*rest.rsplit(" ", 1), stdin='{"session_id": "s1", "cwd": "/tmp/project"}')
            return event["state"]

        self.assertEqual(fire("Notification"), "awaiting_input")
        self.assertEqual(fire("PostToolUse"), "running")
        self.assertEqual(fire("Stop"), "finished")
        self.assertEqual(fire("UserPromptSubmit"), "running")
        # Neither of these is followed by a Stop event.
        self.assertEqual(fire("Interrupt"), "idle")
        self.assertEqual(fire("StopFailure"), "finished")

    def test_example_codex_hooks_follow_a_session_through_its_states(self):
        hooks = json.loads((ROOT / "examples" / "codex-hooks.json").read_text())["hooks"]
        expected = {
            "SessionStart": "running",
            "UserPromptSubmit": "running",
            "PermissionRequest": "awaiting_input",
            "PostToolUse": "running",
            "Stop": "finished",
            "Interrupt": "idle",
            "SessionEnd": "finished",
        }
        self.assertEqual(hooks.keys(), expected.keys())
        for name, state in expected.items():
            with self.subTest(event=name):
                command = hooks[name][0]["hooks"][0]["command"]
                command = command.replace("/Applications/AgentLight.app/Contents/Resources", str(ROOT))
                interpreter, rest = command.split(" ", 1)
                self.assertEqual(interpreter, "bash")
                payload = json.dumps({"session_id": "t1", "cwd": "/tmp/project", "hook_event_name": name})
                [event] = self.run_hook(*rest.rsplit(" ", 1), stdin=payload)
                self.assertEqual((event["session_id"], event["tool"], event["state"]), ("t1", "codex", state))
                self.assertEqual(event["event"] == "session_end", name == "SessionEnd")


if __name__ == "__main__":
    unittest.main()
