#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
merge=home/dot_gemini/antigravity-cli/modify_private_settings.json
test -f "$merge" || {
	echo "missing Antigravity policy" >&2
	exit 1
}
input='{"model":"mine","permissions":{"deny":["command(custom)"],"ask":["mcp(*)"]}}'
once=$(printf '%s' "$input" | sh "$merge")
printf '%s' "$once" | jq -e '.model == "mine" and .agentMode == "auto" and
 .enableTerminalSandbox and .toolPermission == "proceed-in-sandbox" and
 (.permissions.deny | index("command(custom)") and index("read_file(" + env.HOME + "/.ssh)")) and
 .permissions.ask == ["mcp(*)"]' >/dev/null
test "$(printf '%s' "$once" | sh "$merge")" = "$once"
sh "$merge" </dev/null | jq -e '.enableTerminalSandbox and (.permissions.allow == null)' >/dev/null
if echo 'oops' | sh "$merge" 2>/dev/null; then exit 1; fi
for dir in home/dot_agents/skills/*; do
	cmp "home/dot_claude/skills/symlink_${dir##*/}.tmpl" "home/dot_gemini/config/skills/symlink_${dir##*/}.tmpl"
done
cmp home/dot_codex/symlink_AGENTS.md.tmpl home/dot_gemini/symlink_AGENTS.md.tmpl
echo '{"toolPermission":"strict"}' | sh "$merge" | jq -e '.toolPermission=="strict"' >/dev/null
printf '%s' "$once" | jq -e '.permissions.deny | index("read_file(" + env.HOME + "/.dbgate)")' >/dev/null
printf '%s' "$once" | jq -e '.permissions.deny | index("read_file(" + env.HOME + "/.claude.json)") and
 index("read_file(" + env.HOME + "/.pi/agent/auth.json)") and (index("read_file(" + env.HOME + "/.gemini)") == null)' >/dev/null
echo "Antigravity settings and skills: ok"
