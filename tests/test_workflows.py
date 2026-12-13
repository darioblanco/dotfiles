"""Pin the entire reviewed workflow, including its runner, actions and shell steps."""
import hashlib
import tempfile
import unittest
from pathlib import Path

WORKFLOWS = Path(__file__).resolve().parents[1] / ".github/workflows"
REVIEWED = {"check.yaml": 'b2108a46b59ce27381e1600ca3ad365e9d081dfe8008426699e5c53cc53ddb75'}


def reviewed(directory):
    if directory.is_symlink() or not directory.is_dir():
        return False
    files = [p for p in directory.iterdir() if p.name != ".DS_Store"]
    if any(p.is_symlink() or not p.is_file() for p in files):
        return False
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in files} == REVIEWED


class WorkflowPolicy(unittest.TestCase):
    def test_only_reviewed_workflows(self):
        self.assertTrue(reviewed(WORKFLOWS), "Review every workflow change before updating REVIEWED")

    def test_reject_changes(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            path = directory / "check.yaml"
            original = (WORKFLOWS / path.name).read_bytes()
            for before, after in (
                (b"macos-15", b"self-hosted"),
                (b"pull_request:", b"pull_request_target:"),
                (b"contents: read", b"contents: write"),
                (b"persist-credentials: false", b"persist-credentials: true"),
                (b"make lint", b"make eval-live"),
            ):
                with self.subTest(change=after):
                    self.assertIn(before, original)
                    path.write_bytes(original.replace(before, after))
                    self.assertFalse(reviewed(directory))
            path.write_bytes(original)
            (directory / ".DS_Store").touch()
            self.assertTrue(reviewed(directory))
            extra = directory / "extra.yml"
            extra.write_bytes(original)
            self.assertFalse(reviewed(directory))
            extra.unlink()
            path.unlink()
            path.symlink_to(WORKFLOWS / path.name)
            self.assertFalse(reviewed(directory))
            self.assertFalse(reviewed(directory / "missing"))


if __name__ == "__main__":
    unittest.main()
