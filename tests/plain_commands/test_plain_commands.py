import importlib.util
import io
import json
import os
import tempfile
import unittest
from contextlib import redirect_stdout

HOOK = os.path.join(os.path.dirname(__file__), "..", "..", "home", "dot_claude", "hooks", "executable_plain-commands.py")
spec = importlib.util.spec_from_file_location("plain_commands", HOOK)
assert spec and spec.loader
hook = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hook)

SETTINGS = {"sandbox": {"enabled": True, "excludedCommands": [
    "gh *", "gcloud *", "terraform *", "git fetch *", "git pull *", "git push *", "git ls-remote *"]}}


def call(command, settings=SETTINGS, **extra):
    """The hook's deny reason for a Bash call, or None when it says nothing."""
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
        json.dump(settings, f)
    out = io.StringIO()
    try:
        with redirect_stdout(out):
            code = hook.main([f.name], json.dumps({"tool_name": "Bash", "tool_input": {"command": command, **extra}}))
    finally:
        os.unlink(f.name)
    assert code == 0
    if not out.getvalue():
        return None
    answer = json.loads(out.getvalue())["hookSpecificOutput"]
    assert answer["permissionDecision"] == "deny" and answer["hookEventName"] == "PreToolUse", answer
    return answer["permissionDecisionReason"]


class PlainCommandsTest(unittest.TestCase):
    def test_a_plain_excluded_command_passes(self):
        for command in ("gh pr view 1 --repo o/r --json state --jq .state", "git push", "git push --force-with-lease",
                        "terraform -chdir=infra plan", "gh api 'repos/o/r/pulls?per_page=100' --jq '.[].number'"):
            with self.subTest(command=command):
                self.assertIsNone(call(command))

    def test_a_wrapped_excluded_command_is_refused_with_how_to_run_it(self):
        for command in ("cd /w && gh pr list", "gh pr view 1 > out.json", "gh pr view 1 | jq .", "git status; git push",
                        "GH_PAGER=cat gh pr view 1", "env X=1 gh pr view 1", "(cd /w && git push)",
                        "gh pr view 1\ngh pr view 2", "git fetch -q origin && git rebase origin/main"):
            with self.subTest(command=command):
                self.assertIn("leaves the sandbox only as a plain command", call(command) or "")

    def test_git_dash_c_is_refused_when_its_form_is_not_excluded(self):
        self.assertIn("isn't in sandbox.excludedCommands", call("git -C /w push") or "")
        self.assertIn("`git fetch`", call("git -C /w fetch origin") or "")
        listed = {"sandbox": {**SETTINGS["sandbox"], "excludedCommands": [*SETTINGS["sandbox"]["excludedCommands"], "git -C * push *"]}}
        self.assertIsNone(call("git -C /w push", listed))

    def test_commands_that_need_no_login_are_left_alone(self):
        for command in ("cd /w && make check", "git status | head", "git -C /w log -1", "echo 'gh pr merge' > notes.txt",
                        "ls -la; git commit -m 'feat: gh support'"):
            with self.subTest(command=command):
                self.assertIsNone(call(command))

    def test_it_stays_quiet_when_the_sandbox_does_not_apply(self):
        self.assertIsNone(call("cd /w && gh pr list", dangerouslyDisableSandbox=True))
        self.assertIsNone(call("cd /w && gh pr list", {"sandbox": {**SETTINGS["sandbox"], "enabled": False}}))
        self.assertIsNone(call("cd /w && gh pr list", {"sandbox": {"enabled": True}}))
        self.assertIsNone(call("cd /w && gh pr list", {}))

    def test_anything_it_cannot_read_passes_to_the_sandbox_and_the_rules(self):
        self.assertIsNone(call("gh pr view 'unbalanced && x"))
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(hook.main(["/nonexistent/settings.json"], "{}"), 0)
            self.assertEqual(hook.main([os.devnull], "not json"), 0)
        self.assertEqual(out.getvalue(), "")
        self.assertIsNone(hook.refusal({"tool_name": "Read", "tool_input": {}}, SETTINGS))


if __name__ == "__main__":
    unittest.main()
