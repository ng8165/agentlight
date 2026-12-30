#!/usr/bin/env python3
"""Translate Claude Code/Codex hook JSON into an AgentLight event."""

import json
import os
import sys
import time
import urllib.request


# Background work that means the agent is still busy after its reply ends. Shells and
# monitors are left out because dev servers and log watchers can run indefinitely.
AGENT_TASK_TYPES = {"subagent", "workflow", "teammate", "cloud session"}

DAEMON_URL = os.environ.get("AGENT_STATUS_URL", "http://127.0.0.1:43999/v1/events")


def first(payload, *keys, default=None):
    for key in keys:
        value = payload.get(key)
        if value not in (None, ""):
            return value
    return default


def parse_object(text):
    try:
        value = json.loads(text)
    except ValueError:
        return None
    return value if isinstance(value, dict) else None


def read_input(args):
    """Return (event name, payload). Hooks send their JSON on stdin; Codex's notify appends it as the last argument."""
    payload = parse_object(args[-1]) if args else None
    if payload is not None:
        # One notify command receives every Codex event, so trust the payload's own type.
        event_name = first(payload, "type", default=args[0] if len(args) > 1 else "")
    else:
        event_name = args[0] if args else os.environ.get("AGENT_STATUS_EVENT", "")
        try:
            payload = parse_object(sys.stdin.read()) or {}
        except (OSError, ValueError):
            payload = {}
    return str(event_name).lower(), payload


def has_running_agents(payload):
    tasks = payload.get("background_tasks")
    return isinstance(tasks, list) and any(
        isinstance(task, dict) and task.get("type") in AGENT_TASK_TYPES for task in tasks
    )


def main():
    tool = os.environ.get("AGENT_STATUS_TOOL", "claude").lower()
    event_name, payload = read_input(sys.argv[1:])

    session_id = first(payload, "session_id", "sessionId", "thread-id", "thread_id", default=os.environ.get("AGENT_STATUS_SESSION_ID"))
    cwd = first(payload, "cwd", "working_directory", "workdir", default=os.getcwd())
    if not session_id:
        # Hooks without a session id cannot be safely correlated with another agent.
        return 0

    state_by_event = {
        "notification": "awaiting_input",
        "approval-requested": "awaiting_input",
        "approval_requested": "awaiting_input",
        "permission_request": "awaiting_input",
        "stop": "finished",
        # Claude Code sends these instead of Stop when a turn is cut short. An interrupted
        # turn is idle rather than finished, because there is no new result to look at.
        "stopfailure": "finished",
        "stop_failure": "finished",
        "interrupt": "idle",
        "agent-turn-complete": "finished",
        "agent_turn_complete": "finished",
        "turn-ended": "finished",
        "turn_ended": "finished",
        "sessionstart": "running",
        "session_start": "running",
        "userpromptsubmit": "running",
        "user_prompt_submit": "running",
        "pretooluse": "running",
        "pre_tool_use": "running",
        "posttooluse": "running",
        "post_tool_use": "running",
        "sessionend": "finished",
        "session_end": "finished",
    }
    state = state_by_event.get(event_name, "running")
    if event_name == "stop" and has_running_agents(payload):
        state = "running"
    event = "session_end" if event_name in ("sessionend", "session_end") else event_name
    label = first(payload, "label", "session_name", default=os.path.basename(os.path.normpath(cwd)) or cwd)
    process_id = first(payload, "process_id", "processId", "pid")

    body = {
        "session_id": str(session_id),
        "tool": tool,
        "cwd": cwd,
        "label": label,
        "state": state,
        "timestamp": time.time(),
        "process_id": int(process_id) if str(process_id).isdigit() else None,
        "event": event,
    }
    request = urllib.request.Request(
        DAEMON_URL,
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        urllib.request.urlopen(request, timeout=0.75).read()
    except OSError:
        # Hooks must never block or fail the coding agent if AgentLight is closed.
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
