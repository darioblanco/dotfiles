import io
import json
import os
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest
from contextlib import closing, redirect_stdout
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "report/dot_local/share/agent-report"))
import local


class Local(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        home = Path(tmp.name)
        env = patch.dict(os.environ, HOME=str(home))
        env.start()
        self.addCleanup(env.stop)
        self.paths = [home / ".codex/hooks.json", home / ".claude/settings.json"]
        for p in self.paths:
            p.parent.mkdir()
            p.write_text('{"local":true,"hooks":{"SessionStart":[{"other":true}]}}')
        self.original = [json.loads(p.read_bytes()) for p in self.paths]
        self.event = dict(session_id="private-session", cwd="/private-project",
                          tool_name="Bash", tool_input=dict(command="echo private-argument"),
                          hook_event_name="PermissionRequest", prompt="private-task")

    def test_enable_and_remove(self):
        local.observe("codex", self.event)
        self.assertFalse(local.root().exists())
        local.enable()
        first = [p.read_bytes() for p in self.paths]
        local.enable()
        self.assertEqual(first, [p.read_bytes() for p in self.paths])
        for path in self.paths:
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        local.disable()
        local.disable()
        self.assertEqual([json.loads(p.read_bytes()) for p in self.paths], self.original)
        local.observe("codex", self.event)
        self.assertFalse(local.db().exists())

    def test_invalid_and_symlink(self):
        self.paths[1].write_text("bad")
        with self.assertRaises(ValueError):
            local.enable()
        self.assertEqual(json.loads(self.paths[0].read_bytes()), self.original[0])
        self.paths[1].unlink()
        self.paths[1].symlink_to(self.paths[0])
        with self.assertRaises(ValueError):
            local.enable()

    def test_report_and_retention(self):
        local.enable()
        now = 4000000
        with patch("time.time", return_value=now):
            local.observe("codex", self.event)
            local.observe("claude", dict(self.event, hook_event_name="PostToolUseFailure"))
            local.observe("claude", dict(self.event, hook_event_name="PostToolUse"))
            local.observe("claude", dict(self.event, hook_event_name="PostToolUse", prompt="new"))
            local.observe("claude", dict(self.event, hook_event_name="unknown"))
            out = io.StringIO()
            with redirect_stdout(out):
                local.report(7)
        self.assertIn("requests 1", out.getvalue())
        self.assertIn("later success 1/1", out.getvalue())
        self.assertNotIn("private-", out.getvalue())
        self.assertNotIn(b"private-", local.db().read_bytes())
        self.assertEqual(local.db().stat().st_mode & 0o777, 0o600)
        with patch("time.time", return_value=now+29*86400):
            local.prune()
        with closing(sqlite3.connect(local.db())) as con:
            self.assertEqual(con.execute("select count(*) from events").fetchone()[0], 0)

    def test_scoped_retries(self):
        local.enable()
        fail = dict(self.event, hook_event_name="PostToolUseFailure")
        ok = dict(self.event, hook_event_name="PostToolUse")
        with patch("time.time", return_value=4000000):
            local.observe("claude", fail)
            for change in (dict(session_id="other"), dict(cwd="other"), dict(tool_input={"command":"other"})):
                local.observe("claude", dict(ok, **change))
        with patch("time.time", return_value=4003601):
            local.observe("claude", ok)
            out = io.StringIO()
            with redirect_stdout(out):
                local.report(7)
        self.assertIn("later success 0/1", out.getvalue())

    def test_conflicts_and_rollback(self):
        one,two = self.paths
        for data in ("[]", '{"hooks":{"SessionStart":false}}'):
            two.write_text(data)
            with self.assertRaises(ValueError):
                local.enable()
        two.write_text("{}")
        with self.assertRaises(ValueError):
            local.replace(two, b"stale", b"new")
        original = local.modify
        def conflict(agent, on, old):
            if agent == "claude":
                raise ValueError
            original(agent, on, old)
        for previous in (one.read_bytes(), None):
            if previous is None:
                one.unlink()
            with patch.object(local, "modify", conflict), self.assertRaises(ValueError):
                local.enable()
            self.assertEqual(one.read_bytes() if one.exists() else None, previous)
        local.disable()

    def test_private_paths(self):
        local.root().mkdir(parents=True, mode=0o755)
        local.root().chmod(0o755)
        with self.assertRaises(ValueError):
            local.enable()
        local.root().chmod(0o700)
        with self.assertRaises(ValueError):
            with local.connection():
                self.fail()
        local.db().symlink_to(self.paths[1])
        with self.assertRaises(ValueError):
            local.enable()

    def test_version_and_missing_id(self):
        local.enable()
        path = Path.home()/".agents/AGENTS.md"
        path.parent.mkdir()
        old = local.version("codex")
        path.write_text("changed")
        self.assertNotEqual(local.version("codex"), old)
        local.observe("codex", dict(self.event, session_id=None))
        with closing(sqlite3.connect(local.db())) as con:
            self.assertIsNone(con.execute("select session from events").fetchone()[0])

    def test_key_write_failure(self):
        with patch.object(local.secrets, "token_bytes", side_effect=OSError), self.assertRaises(OSError):
            local.enable()
        self.assertEqual(self.original, [json.loads(p.read_bytes()) for p in self.paths])

    def test_interrupted_apply(self):
        with patch.object(local, "modify"), self.assertRaises(ValueError):
            local.enable()
        self.assertFalse((local.root()/"key").exists())

    def test_shared_group(self):
        original = {"hooks":{"Stop":[{"hooks":[{"type":"command","command":"other"}]}]}}
        own = dict(local.groups("claude"))["Stop"]["hooks"][0]
        shared = json.loads(json.dumps(original))
        shared["hooks"]["Stop"][0]["hooks"].append(own)
        raw = json.dumps(shared).encode()
        added = json.loads(local.merge("claude", True, raw))
        self.assertEqual(added["hooks"]["Stop"], shared["hooks"]["Stop"])
        self.assertEqual(json.loads(local.merge("claude", False, raw)), original)

    def test_conflicting_state(self):
        local.root().mkdir(mode=0o700,parents=True)
        for file in [local.root()/"key",local.db()]:
            file.write_text("unrelated")
            for action in (local.disable, local.enable):
                with self.assertRaises((ValueError, sqlite3.DatabaseError)):
                    action()
                self.assertEqual(file.read_text(),"unrelated")
            file.unlink()
        with closing(sqlite3.connect(local.db())) as con:
            con.execute("CREATE TABLE unrelated(n)")
        original = local.db().read_bytes()
        for action in (local.disable, local.enable):
            with self.assertRaises(ValueError):
                action()
            self.assertEqual(local.db().read_bytes(),original)

    def test_foreign_key(self):
        local.enable()
        key = local.root()/"key"
        key.write_bytes(b"x"*32)
        original = local.db().read_bytes()
        for action in (local.disable, local.enable):
            with self.assertRaises(ValueError):
                action()
            self.assertEqual(key.read_bytes(),b"x"*32)
            self.assertEqual(local.db().read_bytes(),original)

    def test_write_failure(self):
        with patch.object(local, "replace", side_effect=OSError), self.assertRaises(OSError):
            local.enable()
        self.assertFalse(local.db().exists())
