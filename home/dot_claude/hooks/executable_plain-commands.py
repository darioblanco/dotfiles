#!/usr/bin/env python3
"""Claude Code PreToolUse hook on Bash: refuse a wrapped command that needs to leave the sandbox.

    python3 -I -B ~/.claude/hooks/plain-commands.py [settings.json]

Commands in sandbox.excludedCommands (gh, git push, gcloud...) run outside the sandbox, with the
user's logins, only as a plain command. Wrapped in `cd … &&`, `;`, a pipe, a redirection or a
variable assignment, or written as `git -C <dir> push` when that form isn't listed, they stay
sandboxed and fail as if logged out. This hook refuses them at once and says how to run them, so
the retry is right the first time. It never allows anything, and stays quiet when the sandbox is
off, the call already asks to run unsandboxed, or it can't read the command.
"""
import fnmatch
import json
import os
import re
import shlex
import sys

OPERATORS = set("();<>|&")
ASSIGNMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")


def segments(command):
    """The command's simple commands as their words, and whether anything wraps them: an operator,
    a redirection, a leading assignment or a second line."""
    lexer = shlex.shlex(command, posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    lexer.commenters = ""
    found, current, wrapped = [], [], "\n" in command.strip()
    for token in lexer:
        if token and set(token) <= OPERATORS:
            wrapped = True
            found.append(current)
            current = []
        else:
            current.append(token)
    found.append(current)
    words = [w for w in found if w]
    for w in words:
        while w and (ASSIGNMENT.match(w[0]) or w[0] == "env"):
            wrapped = True
            w.pop(0)
    return [w for w in words if w], wrapped


def excluded(words, patterns):
    """Whether these words, as one command, match an excludedCommands pattern (a glob; `x *` also
    matches `x` alone)."""
    text = " ".join(words)
    return any(fnmatch.fnmatchcase(text, p) or (p.endswith(" *") and fnmatch.fnmatchcase(text, p[:-2])) for p in patterns)


def without_directory(words):
    """`git -C <dir> push …` as `git push …`, or None when it has no -C."""
    if len(words) > 2 and words[0] == "git" and words[1] == "-C":
        return [words[0], *words[3:]]
    return None


def refusal(event, settings):
    """Why this Bash call would fail inside the sandbox, or None."""
    if event.get("tool_name") != "Bash":
        return None
    call = event.get("tool_input") or {}
    sandbox = settings.get("sandbox") or {}
    patterns = sandbox.get("excludedCommands") or []
    if call.get("dangerouslyDisableSandbox") or not sandbox.get("enabled"):
        return None
    try:
        commands, wrapped = segments(call.get("command", ""))
    except ValueError:
        return None
    if not wrapped and len(commands) == 1 and excluded(commands[0], patterns):
        return None
    for words in commands:
        if excluded(words, patterns):
            return (f"`{' '.join(words[:2])}` leaves the sandbox only as a plain command, so here it would run "
                    "without your logins. Run it on its own: no `cd … &&`, `;`, pipe, redirection or "
                    "variable before it; use the tool's own directory or output flags (`--repo`, `--jq`, "
                    "`-chdir`), and change directory in a separate call.")
        short = without_directory(words)
        if short and excluded(short, patterns):
            return (f"`git -C <dir> {short[1]}` isn't in sandbox.excludedCommands, so it runs in the sandbox "
                    f"without your logins. Change to the repository in a separate call, then run `git {short[1]}` "
                    "on its own.")
    return None


def main(argv, stdin):
    path = argv[0] if argv else os.path.expanduser("~/.claude/settings.json")
    try:
        with open(path) as f:
            settings = json.load(f)
        why = refusal(json.loads(stdin), settings)
    except (OSError, ValueError, AttributeError, TypeError):
        # A hint, not a guard: when it can't tell, the sandbox and the permission rules still decide.
        why = None
    if why:
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": f"plain-commands: {why}",
        }}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:], sys.stdin.read()))
