#!/bin/sh
# Checks that the Codex hooks merge removes only the former worktree sweep and keeps every other hook.
set -eu
merge="$(cd "$(dirname "$0")" && pwd -P)/../home/dot_codex/modify_private_hooks.json"
fail() {
	printf 'codex hooks merge: %s\n' "$1" >&2
	exit 1
}
other='{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"other"}]},{"hooks":[{"type":"command","command":"~/.local/bin/git-worktree-sweep --hook","timeout":5}]}],"Stop":[{"hooks":[{"type":"command","command":"stop"}]}]}}'
once=$(printf '%s' "$other" | sh "$merge")
printf '%s' "$once" | jq -e '
  (.hooks.SessionStart | map(.hooks[0].command)) == ["other"]
  and .hooks.Stop[0].hooks[0].command == "stop"' >/dev/null || fail "didn't keep the other hooks: $once"
[ "$(printf '%s' "$once" | sh "$merge")" = "$once" ] || fail "isn't idempotent"
printf '' | sh "$merge" | jq -e '.hooks.SessionStart == null' >/dev/null || fail "installed an unexpected hook"
echo "codex hooks merge: ok"
