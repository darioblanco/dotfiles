"""Synthetic hook payloads only."""
import unittest
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "report/dot_local/share/agent-report"))

from events import normalize


class Events(unittest.TestCase):
    def test_lifecycle_and_unsupported(self):
        for event, kind in (("SessionStart", "start"), ("Stop", "stop")):
            for agent in ("codex", "claude"):
                self.assertEqual(normalize(agent, {"hook_event_name": event}), (kind, "all"))
        notice = dict(hook_event_name="Notification", notification_type="permission_prompt")
        self.assertEqual(normalize("claude", notice), ("delayed", "all"))
        self.assertIsNone(normalize("codex", notice))
        self.assertIsNone(normalize("claude", dict(notice, notification_type="idle_prompt")))
        self.assertIsNone(normalize("other", dict(hook_event_name="Stop")))
        for bad in (None, {}, {"hook_event_name": []}, {"hook_event_name": "PermissionRequest"},
                    {"hook_event_name": "PermissionRequest", "tool_name": []}):
            self.assertIsNone(normalize("claude", bad))

    def test_outcome(self):
        event = dict(tool_name="Bash", tool_input={"command": "make test"})
        for agent, name, kind in (("claude", "PermissionDenied", "denial"),
                                  ("claude", "PostToolUseFailure", "failure"),
                                  ("claude", "PostToolUse", "success"),
                                  ("codex", "PostToolUse", "unknown")):
            self.assertEqual(normalize(agent, dict(event, hook_event_name=name)), (kind, "checks"))
        for name in ("PermissionDenied", "PostToolUseFailure"):
            self.assertIsNone(normalize("codex", dict(event, hook_event_name=name)))
        for response, outcome in (({"exit_code": 0}, "success"),
                                  ({"metadata": {"exit_code": 2}}, "failure"),
                                  ({"exit_code": False}, "unknown"),
                                  ({"metadata": []}, "unknown"),
                                  ("output containing exit_code 0", "unknown")):
            row = dict(event, hook_event_name="PostToolUse", tool_response=response)
            self.assertEqual(normalize("codex", row), (outcome, "checks"))

    def test_tools(self):
        for name, category in (("apply_patch", "edit"), ("Read", "read"),
                               ("mcp__private__tool", "integration"), ("secret", "other")):
            row = dict(hook_event_name="PostToolUse", tool_name=name, tool_response={"isError": True})
            kind = "failure" if category == "integration" else "unknown"
            self.assertEqual(normalize("codex", row), (kind, category))

    def test_commands(self):
        for cmd, category in (
            ("gh pr view --jq '.checks | .[]'", "github-read"),
            ('gh pr view --jq ".checks | .[]"', "github-read"),
            ("gh pr checks --watch", "watch"), ("gh run watch", "watch"),
            ("gh api graphql -f query=secret", "github-api"),
            ("gh auth status", "github-other"), ("gh pr merge", "github-write"),
            ("git status", "git-read"), ("git diff -- secret\\|name", "git-read"),
            ("git push origin secret", "git-write"), ("git bisect", "other-shell"),
            ("git status && git diff", "chain"), ("git diff | grep secret", "pipeline"),
            ("git status || exit", "chain"), ("ls\ngit status", "chain"),
            ("ls > secret", "redirect"), ('echo "$(private)"', "substitution"),
            ("echo `secret`", "substitution"), ("git log '", "complex"),
            ("pytest", "checks"), ("bun test", "checks"), ("npm install", "packages"),
            ("private", "other-shell"), (None, "other-shell"), ("", "other-shell"),
        ):
            with self.subTest(cmd=cmd):
                event = dict(hook_event_name="PermissionRequest", tool_name="Bash",
                             tool_input=dict(command=cmd))
                self.assertEqual(normalize("codex", event), ("request", category))

    def test_background(self):
        row = dict(hook_event_name="PostToolUse", tool_name="Bash")
        for fields in ({"tool_input":{"run_in_background":True}}, {"tool_response":{"backgroundTaskId":"job","exit_code":0}}):
            self.assertEqual(normalize("claude",dict(row,**fields))[0],"unknown")
