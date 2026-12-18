"""Lossy telemetry labels. Never use these heuristics for permission decisions."""
import shlex


def _shell(command):
    if not isinstance(command, str) or not command.strip():
        return "other-shell"
    # Count the first unquoted operator. A quoted jq filter is a single argument.
    quote = ""
    escaped = False
    command = command.strip()
    for i, char in enumerate(command):
        if escaped:
            escaped = False
        elif quote == "'":
            if char == quote:
                quote = ""
        elif char == "\\":
            escaped = True
        elif char == "`" or command.startswith("$(", i):
            return "substitution"
        elif quote:
            if char == quote:
                quote = ""
        elif char in "'\"":
            quote = char
        elif char in ";&\n" or command.startswith("||", i):
            return "chain"
        elif char == "|":
            return "pipeline"
        elif char in "<>":
            return "redirect"
    try:
        args = shlex.split(command)
    except ValueError:
        return "complex"
    exe = args[0].rsplit("/", 1)[-1]
    sub, action = (args[1:3] + ["", ""])[:2]
    if exe == "gh":
        if sub == "api":
            return "github-api"
        if (sub, action) == ("run", "watch") or ((sub, action) == ("pr", "checks") and "--watch" in args):
            return "watch"
        if sub in ("pr", "issue", "run", "repo"):
            if action in ("view", "list", "checks", "diff", "status"):
                return "github-read"
            if action in ("merge", "create", "edit", "close", "review", "comment", "rerun", "cancel"):
                return "github-write"
        return "github-other"
    if exe == "git":
        if sub in ("diff", "status", "log", "show", "ls-files", "rev-parse", "ls-remote", "describe"):
            return "git-read"
        if sub in ("push", "pull", "fetch", "switch", "restore", "add", "commit", "merge", "rebase"):
            return "git-write"
    if exe in ("pytest", "shellcheck", "shfmt", "actionlint", "gitleaks") or (
        exe in ("make", "npm", "bun", "pnpm", "cargo", "go", "yarn") and
        sub in ("test", "check", "lint", "verify", "validate", "doctor", "build", "typecheck")
    ):
        return "checks"
    if exe in ("brew", "npm", "uv", "bun", "pnpm", "pip", "mise", "yarn"):
        return "packages"
    return "other-shell"


def _category(tool, args):
    if tool == "Bash":
        return _shell(args.get("command") if isinstance(args, dict) else None)
    if tool.startswith("mcp__"):
        return "integration"
    if tool in ("Edit", "Write", "MultiEdit", "apply_patch"):
        return "edit"
    if tool in ("Read", "Glob", "Grep"):
        return "read"
    return "other"


def _outcome(agent, tool, response, args):
    # Codex PostToolUse also fires on nonzero exits. Never infer status from stdout.
    if tool == "Bash" and ((isinstance(args, dict) and args.get("run_in_background")) or
                           (isinstance(response, dict) and response.get("backgroundTaskId"))):
        return "unknown"
    if isinstance(response, dict):
        if tool == "Bash":
            metadata = response.get("metadata")
            code = response.get("exit_code", metadata.get("exit_code") if isinstance(metadata, dict) else None)
            if type(code) is int:
                return "failure" if code else "success"
        if tool.startswith("mcp__") and type(response.get("isError")) is bool:
            return "failure" if response["isError"] else "success"
    return "success" if agent == "claude" else "unknown"


def normalize(agent, obj):
    """Emit only fixed labels, even if a tool name or argument is private."""
    if agent not in ("codex", "claude") or not isinstance(obj, dict):
        return None
    event = obj.get("hook_event_name")
    if event == "SessionStart":
        return "start", "all"
    if event == "Stop":
        return "stop", "all"
    if agent == "claude" and event == "Notification" and obj.get("notification_type") == "permission_prompt":
        return "delayed", "all"
    tool = obj.get("tool_name")
    if not isinstance(tool, str) or not tool:
        return None
    if event == "PermissionRequest":
        kind = "request"
    elif agent == "claude" and event == "PermissionDenied":
        kind = "denial"
    elif agent == "claude" and event == "PostToolUseFailure":
        kind = "failure"
    elif event == "PostToolUse":
        kind = _outcome(agent, tool, obj.get("tool_response"), obj.get("tool_input"))
    else:
        return None
    return kind, _category(tool, obj.get("tool_input"))
