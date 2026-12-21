"""Entry point for the opt-in report."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
from subprocess import run, DEVNULL, PIPE
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import local

LABEL = "local.agent-report.prune"


def schedule(enable):
    path = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
    service = "gui/" + str(os.getuid())
    args = ["/usr/bin/python3", "-ISB", str(Path(__file__).resolve()), "--prune"]
    desired = plistlib.dumps(dict(Label=LABEL, RunAtLoad=True, StartInterval=86400, ProgramArguments=args))

    def launch(*args):
        return run(["/bin/launchctl", *args], timeout=10,
                   stdout=PIPE, stderr=DEVNULL, text=True)

    if path.is_symlink() or path.parent.is_symlink() or (path.exists() and path.read_bytes() != desired):
        raise ValueError("unexpected cleanup job")
    job = launch("print", service+"/"+LABEL)
    loaded = job.returncode == 0
    if loaded:
        lines = [line.strip() for line in job.stdout.splitlines()]
        expected = "arguments = {\n" + "\n".join(args) + "\n}"
        if not path.exists() or "path = "+str(path) not in lines or expected not in "\n".join(lines):
            raise ValueError("unrecognized cleanup service")
    if enable:
        if not path.exists():
            path.parent.mkdir(parents=True, exist_ok=True)
            local.replace(path, None, desired)
        if not loaded and launch("bootstrap", service, str(path)).returncode:
            raise ValueError("cleanup unavailable")
    elif path.exists():
        if loaded and launch("bootout", service+"/"+LABEL).returncode:
            raise ValueError("cleanup still loaded")
        path.unlink()


def main(args):
    os.umask(0o077)
    if args[:1] == ["modify"]:
        _, agent, action, digest = args
        raw = sys.stdin.buffer.read()
        if hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError("settings changed")
        sys.stdout.buffer.write(local.merge(agent, action == "add", raw or None))
        return
    if args[:1] == ["observe"]:
        try:
            raw = sys.stdin.buffer.read(262145)
            if len(raw) <= 262144:
                local.observe(args[1], json.loads(raw))
        except Exception:
            pass  # Observer failures never decide permissions or echo a payload.
        return
    parser = argparse.ArgumentParser(description="Local hook statistics for the default user profiles.")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--enable", action="store_true", help="register local hooks and daily cleanup")
    group.add_argument("--disable", action="store_true", help="remove owned hooks and erase measurements")
    group.add_argument("--prune", action="store_true", help=argparse.SUPPRESS)
    group.add_argument("--github", action="store_true", help="also read live authored PR metadata using gh")
    parser.add_argument("--days", type=int, default=7, choices=range(1, local.KEEP+1), metavar="1..28")
    options = parser.parse_args(args)
    if options.enable or options.disable:
        with local.locked("lifecycle"):
            if options.enable:
                for var, default in [("CODEX_HOME", ".codex"), ("CLAUDE_CONFIG_DIR", ".claude")]:
                    if os.getenv(var) and Path(os.environ[var]) != Path.home()/default:
                        raise ValueError("custom profile")
                previous = (Path.home()/"Library/LaunchAgents"/(LABEL+".plist")).exists()
                try:
                    schedule(True)
                    local.enable()
                except Exception:
                    if not previous and (Path.home()/"Library/LaunchAgents"/(LABEL+".plist")).exists():
                        schedule(False)
                    raise
                print("Review new hooks with /hooks in Codex. Start fresh sessions. Retention is 28 days.")
            else:
                missing = local.disable()
                schedule(False)
                if missing:
                    sys.exit("Measurements erased. Repair settings and rerun --disable for "+", ".join(missing))
                print("Removed report hooks and erased measurements.")
    elif options.prune:
        local.prune()
    else:
        local.report(options.days)
        if options.github:
            import delivery
            delivery.report(options.days)


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except Exception as error:
        sys.exit("Report failed ("+type(error).__name__+"). Check the default settings, state directory and launch agent.")
