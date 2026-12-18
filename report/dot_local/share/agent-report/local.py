"""Private event store and lifecycle. No CLI, git or network calls in the observer."""
import contextlib
import fcntl
import hashlib
import hmac
import json
import os
from pathlib import Path
import secrets
import shlex
import sqlite3
import statistics
import subprocess
import tempfile
import time

from events import normalize

DAY = 86400
KEEP = 28
CLIENTS = ("codex", "claude")


def root():
    return Path.home() / ".local/state/agent-report"


def db():
    return root() / "counts.sqlite"


def settings():
    return dict(codex=Path.home()/".codex/hooks.json", claude=Path.home()/".claude/settings.json")


def groups(agent):
    cmd = shlex.join(["/usr/bin/sandbox-exec", "-p", "(version 1)(allow default)(deny network*)",
                      "/usr/bin/python3", "-ISB", str(Path(__file__).with_name("main.py")), "observe", agent])
    names = ["SessionStart", "Stop", "PermissionRequest", "PostToolUse"]
    if agent == "claude":
        names.extend(["PostToolUseFailure", "PermissionDenied", "Notification"])
    for name in names:
        group = {"hooks": [{"type": "command", "command": cmd + " 2>/dev/null || :", "timeout": 3}]}
        if name == "Notification":
            group["matcher"] = "permission_prompt"
        yield name, group


def replace(path, old, new):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        f.write(new)
    try:
        if path.is_symlink() or (path.read_bytes() if path.exists() else None) != old:
            raise ValueError("settings changed")
        os.replace(f.name, path)
    finally:
        Path(f.name).unlink(missing_ok=True)


def contains(entries, own):
    return any(own in entry.get("hooks", []) for entry in entries)


def merge(agent, on, old):
    obj = json.loads(old if old is not None else b"{}")
    if not isinstance(obj, dict) or not isinstance(obj.get("hooks", {}), dict):
        raise ValueError("invalid configuration")
    hooks = obj.get("hooks", {})
    for name, group in groups(agent):
        entries = hooks.get(name, [])
        if not isinstance(entries, list):
            raise ValueError("invalid hook group")
        own = group["hooks"][0]
        if on and not contains(entries, own):
            hooks[name] = entries + [group]
        if not on:
            for entry in entries[:]:
                commands = entry.get("hooks", [])
                if own in commands:
                    entry["hooks"] = [c for c in commands if c != own]
                    if not entry["hooks"]:
                        entries.remove(entry)
                        if not entries:
                            hooks.pop(name)
    if on:
        obj["hooks"] = hooks
    if old is not None and obj == json.loads(old):
        return old
    return (json.dumps(obj, indent=2, ensure_ascii=False)+"\n").encode()


def modify(agent, on, old):
    """Run a dedicated chezmoi modify script without applying unrelated settings."""
    path = settings()[agent]
    with tempfile.TemporaryDirectory() as tmp:
        base = Path(tmp)
        source = base/"source"
        script = source/("dot_"+agent)/("modify_private_"+path.name)
        script.parent.mkdir(parents=True)
        args = ["/usr/bin/python3", "-ISB", str(Path(__file__).with_name("main.py")),
                "modify", agent, "add" if on else "remove", hashlib.sha256(old or b"").hexdigest()]
        script.write_text("#!/bin/sh\nexec "+shlex.join(args)+"\n")
        config = base/"config.toml"
        config.touch()
        subprocess.run(["chezmoi", "apply", "--config", str(config), "--source", str(source),
                        "--persistent-state", str(base/"state"), "--no-tty", str(path)],
                       check=True, timeout=15, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def configure(on, clients=CLIENTS):
    pending = []
    for agent in clients:
        path = settings()[agent]
        if path.parent.is_symlink() or path.is_symlink():
            raise ValueError("linked settings")
        if not path.exists() and not on:
            continue
        path.parent.mkdir(mode=0o700, exist_ok=True)
        old = path.read_bytes() if path.exists() else None
        new = merge(agent, on, old)
        if old != new:
            pending.append((agent, path, old, new))
    done = []
    try:
        for agent, path, old, new in pending:
            done.append((path, old, new))
            modify(agent, on, old)
            if path.read_bytes() != new:
                raise ValueError("unexpected settings")
    except Exception:
        for path, old, new in reversed(done):
            if path.exists() and path.read_bytes() == new:
                if old is not None:
                    replace(path, new, old)
                else:
                    path.unlink()
        raise


@contextlib.contextmanager
def locked(name="lock"):
    base = root()
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    if base.is_symlink() or base.stat().st_uid != os.getuid() or base.stat().st_mode & 0o077:
        raise ValueError("unsafe state directory")
    with open(os.open(base/name, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600), "rb+") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        if any((base/name).is_symlink() for name in ("key", "counts.sqlite", "counts.sqlite-journal")):
            raise ValueError("unsafe database path")
        yield


@contextlib.contextmanager
def connection():
    with locked():
        if not (root()/"key").is_file() or not db().is_file():
            raise ValueError("collection disabled")
        verify_state()
        with contextlib.closing(sqlite3.connect(db(), timeout=1)) as con, con:
            con.execute("PRAGMA secure_delete=ON")
            con.execute("DELETE FROM events WHERE ts < ?", (int(time.time()) - KEEP*DAY,))
            yield con


TABLE = ("CREATE TABLE events(ts INTEGER, agent TEXT, session TEXT, "
         "workspace TEXT, version TEXT, kind TEXT, category TEXT, operation TEXT)")
INDEX = "CREATE INDEX oldest ON events(ts)"
IDENTITY = "CREATE TABLE report_identity(key_digest BLOB)"


def verify_state():
    # Match the entire schema before adopting or erasing an existing database.
    key = root()/"key"
    if key.exists() and (not db().exists() or not key.is_file() or key.stat().st_size != 32):
        raise ValueError("unrecognized report key")
    if db().exists():
        with contextlib.closing(sqlite3.connect(db().as_uri()+"?mode=ro&immutable=1", uri=True)) as con:
            if set(con.execute("SELECT sql FROM sqlite_master")) != {(TABLE,), (INDEX,), (IDENTITY,)}:
                raise ValueError("unrecognized report database")
            if not key.exists() or con.execute("SELECT key_digest FROM report_identity").fetchall() != [
                    (hashlib.sha256(key.read_bytes()).digest(),)]:
                raise ValueError("report key mismatch")


def enable():
    with locked():
        verify_state()
        key = root()/"key"
        fresh = not db().exists()
        if fresh:
            secret = secrets.token_bytes(32)
            os.close(os.open(db(), os.O_CREAT | os.O_EXCL | os.O_RDWR, 0o600))
            try:
                with contextlib.closing(sqlite3.connect(db())) as con, con:
                    con.execute(TABLE)
                    con.execute(INDEX)
                    con.execute(IDENTITY)
                    con.execute("INSERT INTO report_identity VALUES (?)", (hashlib.sha256(secret).digest(),))
                replace(key, None, secret)
            except Exception:
                db().unlink()
                raise
        try:
            configure(True)
        except Exception:
            if fresh:
                verify_state()
                key.unlink()
                db().unlink()
            raise


def disable():
    with locked():
        verify_state()
        (root()/"key").unlink(missing_ok=True)
        db().unlink(missing_ok=True)
        missing = []
        for agent in CLIENTS:
            try:
                configure(False, [agent])
            except Exception:
                missing.append(agent)
        return missing


def prune():
    if db().is_file():
        with connection():
            pass


def version(agent):
    files = [".agents/AGENTS.md", ".agents/skills/run-goal/SKILL.md"]
    if agent == "claude":
        files.append(".claude/rules/sandbox.md")
    digest = hashlib.sha256()
    for filename in files:
        p = Path.home()/filename
        if p.is_file() and not p.is_symlink():
            digest.update(hashlib.sha256(p.read_bytes()).digest())
    return digest.hexdigest()[:10]


def observe(agent, obj):
    event = normalize(agent, obj)
    if not event or not (root()/"key").is_file():
        return
    with connection() as con:
        key = (root()/"key").read_bytes()
        def token(domain, value):
            if not isinstance(value, str) or not value:
                return None
            return hmac.digest(key, (domain+"\0"+value).encode(), "sha256")[:16]
        session = token("session", obj.get("session_id"))
        cwd = token("workspace", obj.get("cwd"))
        operation = None
        if session and cwd and obj.get("tool_name") == "Bash" and event[0] in ("failure", "success"):
            operation = token(session.hex(), (obj.get("tool_input") or {}).get("command"))
        con.execute("INSERT INTO events VALUES(?,?,?,?,?,?,?,?)",
                    (int(time.time()), agent, session, cwd, version(agent), *event, operation))


def report(days):
    if not (root()/"key").is_file():
        print("Collection off. Use agent-report --enable to opt in.")
        return
    now = int(time.time())
    print(f"Last {days} days. Hook requests include automated decisions.")
    with connection() as con:
        for agent in CLIENTS:
            path = settings()[agent]
            hooks = json.loads(path.read_bytes()).get("hooks", {}) if path.exists() else {}
            registered = all(contains(hooks.get(k, []), g["hooks"][0]) for k,g in groups(agent))
            print(agent, "registered" if registered else "hooks missing", "current guidance", version(agent))
            rows = con.execute("SELECT ts, session, workspace, version, kind, category, operation "
                               "FROM events WHERE ts BETWEEN ? AND ? AND agent=? ORDER BY ts,rowid",
                               (now-days*DAY, now, agent))
            summarize(rows)
    print("Elapsed spans are first to last observed event. A later success does not prove independent recovery.")


def summarize(rows):
    from collections import Counter, defaultdict
    counts, requests = defaultdict(Counter), Counter()
    spans, workspaces, pending = {}, set(), {}
    recovered = failed = 0
    for ts, sid, cwd, rev, kind, category, op in rows:
        counts[rev][kind] += 1
        if kind == "request":
            requests[category] += 1
        if sid:
            spans[sid] = (spans.get(sid, (ts,))[0], ts)
        if cwd:
            workspaces.add(cwd)
        if op:
            key = sid, cwd, op
            if kind == "failure":
                failed += 1
                pending[key] = ts
            elif kind == "success" and key in pending and ts-pending.pop(key) <= 3600:
                recovered += 1
    if not counts:
        print("  No events observed.")
        return
    lengths = [b-a for a,b in spans.values() if b>a]
    elapsed = f"{statistics.median(lengths)/60:.1f} min" if lengths else "unknown"
    print(f"  {len(spans)} sessions, {len(workspaces)} working directories, median nonzero span {elapsed}")
    for rev,c in counts.items():
        print(f"  {rev} starts {c['start']}, requests {c['request']}, delayed {c['delayed']}, "
              f"denials {c['denial']}, tool success {c['success']}, failure {c['failure']}, unknown {c['unknown']}")
    if requests:
        print("  Requests by operation", ", ".join(f"{k} {v}" for k,v in requests.most_common()))
    print("  Failed shell calls with identical later success", f"{recovered}/{failed}" if failed else "unknown")
