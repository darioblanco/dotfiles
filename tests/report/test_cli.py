import io
import json
import os
import runpy
from subprocess import CompletedProcess
from pathlib import Path
import sys
import tempfile
import unittest
from contextlib import ExitStack, redirect_stdout
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "report/dot_local/share/agent-report"))
import main


class CLI(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        stack = ExitStack()
        self.addCleanup(stack.close)
        stack.enter_context(patch.dict(os.environ, HOME=tmp.name, CODEX_HOME="", CLAUDE_CONFIG_DIR=""))
        stack.enter_context(redirect_stdout(io.StringIO()))
        self.run_mock = stack.enter_context(patch.object(main,"run"))
        self.absent = CompletedProcess([], 113, "")
        self.ok = CompletedProcess([], 0, "")
        self.run_mock.side_effect = lambda cmd, **kw: self.absent if cmd[1]=="print" else self.ok

    def test_lifecycle(self):
        main.main([])
        self.assertIn("Collection off", sys.stdout.getvalue())
        main.main(["--enable"])
        main.main(["--enable"])
        main.main(["--prune"])
        main.main(["--days", "7"])
        self.assertIn("No events observed", sys.stdout.getvalue())
        with patch("delivery.report") as report:
            main.main(["--github"])
            report.assert_called_once_with(7)
        self.run_mock.side_effect = None
        self.run_mock.return_value = self.absent
        with self.assertRaises(ValueError):
            main.schedule(True)
        path = Path.home()/"Library/LaunchAgents"/(main.LABEL+".plist")
        self.run_mock.side_effect = [CompletedProcess([],0,"path = "+str(path)+"\narguments = {\n/usr/bin/python3\n-ISB\n"+str(Path(main.__file__).resolve())+"\n--prune\n}"), self.absent]
        with self.assertRaises(ValueError):
            main.schedule(False)
        self.run_mock.side_effect = None
        main.main(["--disable"])
        main.main(["--disable"])

    def test_profile_and_schedule(self):
        with patch.dict(os.environ, CODEX_HOME="custom"), self.assertRaises(ValueError):
            main.main(["--enable"])
        path = Path.home()/"Library/LaunchAgents"/(main.LABEL+".plist")
        path.parent.mkdir(parents=True)
        path.write_text("unrelated")
        with self.assertRaises(ValueError):
            main.schedule(True)
        self.assertEqual(path.read_text(), "unrelated")

    def test_silent_hook(self):
        main.local.enable()
        for data in [b"private", b"x"*262145, json.dumps(dict(hook_event_name="SessionStart")).encode()]:
            with patch("sys.stdin", io.TextIOWrapper(io.BytesIO(data))):
                main.main(["observe", "codex"])
        self.assertEqual(sys.stdout.getvalue(),"")
        main.main([])
        self.assertIn("starts 1", sys.stdout.getvalue())

    def test_entrypoint(self):
        with patch.object(sys, "argv", ["agent-report"]):
            runpy.run_path(main.__file__, run_name="__main__")
        self.assertIn("Collection off", sys.stdout.getvalue())
        (Path.home()/".claude").mkdir()
        (Path.home()/".claude/settings.json").write_text("private-malformed")
        with patch.object(sys, "argv", ["agent-report", "--enable"]), patch("subprocess.run", self.run_mock), self.assertRaises(SystemExit) as exc:
            runpy.run_path(main.__file__, run_name="__main__")
        self.assertTrue(self.run_mock.called)
        self.assertNotIn("private-malformed", str(exc.exception))
        self.assertFalse((Path.home()/"Library/LaunchAgents"/(main.LABEL+".plist")).exists())

    def test_bootstrap_failure(self):
        self.run_mock.side_effect = None
        self.run_mock.return_value = self.absent
        with self.assertRaises(ValueError):
            main.main(["--enable"])
        self.assertFalse((Path.home()/"Library/LaunchAgents"/(main.LABEL+".plist")).exists())

    def test_modify_input(self):
        for digest in ("stale", main.hashlib.sha256(b"{}").hexdigest()):
            with patch("sys.stdin", io.TextIOWrapper(io.BytesIO(b"{}"))), redirect_stdout(io.TextIOWrapper(io.BytesIO())):
                if digest=="stale":
                    with self.assertRaises(ValueError):
                        main.main(["modify","codex","add",digest])
                else:
                    main.main(["modify","codex","add",digest])
                    sys.stdout.flush()
                    self.assertIn(b"SessionStart",sys.stdout.buffer.getvalue())

    def test_partial_removal(self):
        main.main(["--enable"])
        main.local.settings()["claude"].write_text("malformed")
        with self.assertRaises(SystemExit) as problem:
            main.main(["--disable"])
        self.assertIn("claude", str(problem.exception))
        self.assertFalse(main.local.db().exists())
        self.assertFalse((Path.home()/"Library/LaunchAgents"/(main.LABEL+".plist")).exists())
        self.assertNotIn("observe", main.local.settings()["codex"].read_text())

    def test_existing_job(self):
        self.run_mock.side_effect = None
        self.run_mock.return_value = CompletedProcess([],0,"path = unrelated")
        with self.assertRaises(ValueError):
            main.schedule(True)
        self.assertEqual(self.run_mock.call_count,1)
        self.assertFalse((Path.home()/"Library/LaunchAgents"/(main.LABEL+".plist")).exists())

    def test_failure_before_erasure(self):
        main.schedule(True)
        with patch.object(main.local,"disable",side_effect=OSError), self.assertRaises(OSError):
            main.main(["--disable"])
        self.assertTrue((Path.home()/"Library/LaunchAgents"/(main.LABEL+".plist")).exists())

    def test_schedule_lock(self):
        import fcntl
        def verify(enabled):
            with (main.local.root()/"lifecycle").open("a") as f:
                with self.assertRaises(BlockingIOError):
                    fcntl.flock(f, fcntl.LOCK_NB | fcntl.LOCK_EX)
        with patch.object(main, "schedule", verify):
            main.main(["--enable"])
            main.main(["--disable"])
