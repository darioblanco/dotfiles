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
 .permissions.ask == (["mcp(*)", "write_file(" + env.HOME + "/.gemini/config/mcp_config.json)"] | sort)' >/dev/null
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
# Its own folder: built-in skills and the MCP config readable, private parts and settings writes denied.
ag="$HOME/.gemini/antigravity-cli"
old='{"permissions":{"deny":["read_file('"$ag"')","read_file('"$HOME"'/.gemini/config/mcp_config.json)"]}}'
narrowed=$(printf '%s' "$old" | sh "$merge")
printf '%s' "$narrowed" | jq -e --arg ag "$ag" --arg mcp "$HOME/.gemini/config/mcp_config.json" '
 [.permissions.deny[] | select(startswith("read_file(")) | ltrimstr("read_file(") | rtrimstr(")")] as $denied
 | ($ag + "/builtin/skills/x/SKILL.md") as $skill
 | ([$denied[] as $d | select($skill == $d or ($skill | startswith($d + "/")))] == [])
 and ([$denied[] as $d | select($mcp == $d or ($mcp | startswith($d + "/")))] == [])
 and (.permissions.deny | index("read_file(" + $ag + "/conversations)") and index("read_file(" + $ag + "/history.jsonl)")
      and index("write_file(" + $ag + "/settings.json)"))
 and (.permissions.ask | index("write_file(" + $mcp + ")"))' >/dev/null
test "$(printf '%s' "$narrowed" | sh "$merge")" = "$narrowed"
echo "Antigravity settings and skills: ok"
