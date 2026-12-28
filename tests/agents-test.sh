#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" XDG_CONFIG_HOME="$tmp/.config" XDG_DATA_HOME="$tmp/.local/share"
unset AGENT CODEX_HOME CLAUDE_CONFIG_DIR
mkdir -p "$tmp/bin" "$tmp/.codex/rules"
export PATH="$tmp/bin:$PATH"
echo '# deliberate local policy' >"$HOME/.codex/rules/local.rules"
cat >"$tmp/bin/rex" <<'STUB'
#!/bin/sh
case "$*" in
"skill setup --agent codex --agent claude") echo setup >>"$HOME/ran" ;;
"skill status --json") echo '{"harnesses":[{"id":"codex","items":[{"kind":"hook","state":"current"},{"kind":"skill","state":"current"}]},{"id":"claude","items":[{"kind":"hook","state":"current"},{"kind":"skill","state":"current"}]}]}' ;;
*) exit 2 ;;
esac
STUB
chmod +x "$tmp/bin/rex"
for tool in codex claude agy; do
	printf '#!/bin/sh\necho do-not-log\nexit 0\n' >"$tmp/bin/$tool"
	chmod +x "$tmp/bin/$tool"
done
cat >"$tmp/bin/codex" <<'STUB'
#!/bin/sh
case "$*" in
"features list" | "login status") echo do-not-log ;;
*) exit 1 ;;
esac
STUB
test -f agents/install.sh || {
	echo "missing agent-only installer"
	exit 1
}
mkdir -p "$HOME/.claude" "$HOME/.gemini/antigravity-cli"
for file in "$HOME/.claude/settings.json" "$HOME/.gemini/antigravity-cli/settings.json"; do
	echo '{"permissions":{"allow":["private-example"],"ask":["private-review"],"deny":["private-denial"]}}' >"$file"
done
# Rules an earlier version installed: applying takes them out, or they would keep prompting.
retired='["Bash(gh api *-f*)","Bash(gh api *-X*)","Bash(gh secret *)","Bash(docker run *-v *)","Bash(git push *--force*)"]'
jq --argjson old "$retired" '.permissions.ask += $old | .permissions.deny += ["Bash(gh pr merge *)", "Bash(gh * --admin*)"]' \
	"$HOME/.claude/settings.json" >"$tmp/seed"
mv "$tmp/seed" "$HOME/.claude/settings.json"
sh agents/install.sh
cp "$HOME/.claude/settings.json" "$tmp/first"
sh agents/install.sh
cmp "$tmp/first" "$HOME/.claude/settings.json"
for file in "$HOME/.claude/settings.json" "$HOME/.gemini/antigravity-cli/settings.json"; do
	test "$(stat -f %Lp "$file")" = 600
	jq -e '.permissions | (.allow | index("private-example")) and (.ask | index("private-review")) and (.deny | index("private-denial"))' "$file" >/dev/null
done
# Commands that discard work stay denied, once each, after a second install.
jq -e '.permissions.deny as $d | all(
  "Bash(git * --hard*)", "Bash(git clean *)", "Bash(git checkout -- *)", "Bash(git checkout .*)",
  "Bash(git checkout * -- *)", "Bash(git restore *)", "Bash(git stash drop *)", "Bash(git stash clear*)";
  . as $r | [$d[] | select(. == $r)] | length == 1)' "$HOME/.claude/settings.json" >/dev/null
# Git and gh run without a prompt, and git -C network commands keep the user's login.
jq -e '(.permissions.allow | map(select(. == "Bash(git *)" or . == "Bash(gh *)")) | length == 2) and
  (["git -C * fetch *", "git -C * pull *", "git -C * push *", "git -C * ls-remote *"] - .sandbox.excludedCommands == [])' \
	"$HOME/.claude/settings.json" >/dev/null
python3 -ISB tests/claude-rules-test.py "$HOME/.claude/settings.json"
CODEX_HOME="$HOME/.codex" CLAUDE_CONFIG_DIR="$HOME/.claude" sh agents/permissions.sh >"$tmp/report"
if CODEX_HOME="$tmp/custom" sh agents/permissions.sh >/dev/null 2>&1; then exit 1; fi
if CLAUDE_CONFIG_DIR="$tmp/custom" sh agents/permissions.sh >/dev/null 2>&1; then exit 1; fi
grep -q 'Codex.*1 private' "$tmp/report"
grep -q 'Claude.*3 allow' "$tmp/report"
grep -q 'Antigravity.*1 allow' "$tmp/report"
if grep -q 'private-example' "$tmp/report"; then exit 1; fi
echo 'invalid-private-example' >"$HOME/.claude/settings.json.bad"
mv "$HOME/.claude/settings.json" "$tmp/saved"
mv "$HOME/.claude/settings.json.bad" "$HOME/.claude/settings.json"
if sh agents/permissions.sh >"$tmp/report" 2>&1 || grep -q 'private-example' "$tmp/report"; then exit 1; fi
mv "$tmp/saved" "$HOME/.claude/settings.json"
test "$(wc -l <"$tmp/ran")" -eq 2
test ! -e "$HOME/.zshrc" && test ! -e "$HOME/.config/git/config" || exit 1
grep -qx '# deliberate local policy' "$HOME/.codex/rules/local.rules"
sh agents/doctor.sh >"$tmp/result"
if grep -q do-not-log "$tmp/result"; then exit 1; fi
if grep -q 'Skill not from this repo' "$tmp/result"; then exit 1; fi
# Skills from elsewhere are listed once without failing. Links to shared skills and folders the agents own are not.
sneaky=$(printf 'sneaky\033[2K\rok')
mkdir -p "$HOME/.agents/skills/rex" "$HOME/.agents/skills/synced" "$HOME/.agents/skills/.trash" "$HOME/.codex/skills/.system"
touch "$HOME/.agents/skills/.DS_Store"
for skill in .agents/skills/planted .agents/skills/.hidden .agents/skills/..dots .claude/skills/run-goal-copy \
	.claude/skills/.DS_Store .codex/skills/synced .gemini/config/skills/rex ".claude/skills/$sneaky"; do
	mkdir -p "$HOME/$skill"
	printf 'Skill not from this repo: ~/%s\n' "$skill" | tr '\033\r' '??'
done >"$tmp/expected"
ln -s "$HOME/.agents/skills/planted" "$HOME/.claude/skills/planted"
ln -s "$tmp/elsewhere" "$HOME/.codex/skills/linked"
echo 'Skill not from this repo: ~/.codex/skills/linked' >>"$tmp/expected"
sh agents/doctor.sh >"$tmp/result" || {
	echo "doctor failed on a skill from elsewhere"
	exit 1
}
sort "$tmp/expected" >"$tmp/expected-sorted"
grep 'Skill not from this repo' "$tmp/result" | sort >"$tmp/listed"
diff "$tmp/expected-sorted" "$tmp/listed"
rmdir "$HOME/.agents/skills/planted" "$HOME/.agents/skills/.hidden" "$HOME/.agents/skills/..dots" \
	"$HOME/.claude/skills/run-goal-copy" "$HOME/.claude/skills/.DS_Store" "$HOME/.codex/skills/synced" \
	"$HOME/.gemini/config/skills/rex" "$HOME/.claude/skills/$sneaky"
unlink "$HOME/.claude/skills/planted"
unlink "$HOME/.codex/skills/linked"
# A shared skill must match the repo completely: no extra files, changed references or links.
refuses() {
	if sh agents/doctor.sh >"$tmp/result"; then
		echo "doctor accepted $2"
		exit 1
	fi
	grep -q "^Check .agents/skills/$1 (differs" "$tmp/result"
}
touch "$HOME/.agents/skills/run-goal/.DS_Store"
sh agents/doctor.sh >/dev/null
unlink "$HOME/.agents/skills/run-goal/.DS_Store"
for extra in node_modules .DS_Store; do
	mkdir "$HOME/.agents/skills/run-goal/$extra"
	refuses run-goal "an extra $extra directory in a shared skill"
	rmdir "$HOME/.agents/skills/run-goal/$extra"
done
reference="$HOME/.agents/skills/tech-due-diligence/references/report.md"
echo changed >>"$reference"
refuses tech-due-diligence "a changed reference file"
cp home/dot_agents/skills/tech-due-diligence/references/report.md "$tmp/report.md"
unlink "$reference"
ln -s "$tmp/report.md" "$reference"
refuses tech-due-diligence "a link in place of a reference file"
unlink "$reference"
cp "$tmp/report.md" "$reference"
if CODEX_HOME="$HOME/other" sh agents/doctor.sh >/dev/null 2>&1; then
	echo "doctor accepted an unmanaged profile"
	exit 1
fi
if CLAUDE_CONFIG_DIR="$HOME/other" sh agents/install.sh >/dev/null 2>&1; then exit 1; fi
unlink "$HOME/.gemini/config/skills/run-goal"
if sh agents/doctor.sh >"$tmp/result"; then exit 1; fi
grep -q run-goal "$tmp/result"
ln -s "$HOME/.agents/skills/run-goal" "$HOME/.gemini/config/skills/run-goal"
sh agents/install.sh
echo 'exit 1' >"$tmp/bin/agy"
if sh agents/doctor.sh >"$tmp/result"; then exit 1; fi
grep -q 'agy login' "$tmp/result"
AGENT=codex sh agents/doctor.sh >"$tmp/result"
if grep -q agy "$tmp/result"; then exit 1; fi
if AGENT=unknown sh agents/doctor.sh >/dev/null 2>&1; then exit 1; fi
for settings in "$HOME/.claude/settings.json" "$HOME/.codex/hooks.json"; do
	test "$(stat -f %Lp "$settings")" = 600
done
echo '{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"~/.local/bin/git-worktree-sweep --hook","timeout":5}]},{"hooks":[{"type":"command","command":"other"}]}]}}' |
	sh home/dot_claude/modify_private_settings.json |
	jq -e '[.hooks.SessionStart[].hooks[].command]==["other"]' >/dev/null
# The plain-commands hook is added once, next to the user's own hooks, and a second run changes nothing.
hook='{"matcher":"Bash","hooks":[{"type":"command","command":"python3 -I -B ~/.claude/hooks/plain-commands.py","timeout":5}]}'
echo '{"hooks":{"PreToolUse":[{"matcher":"Edit","hooks":[{"type":"command","command":"mine"}]}]}}' |
	sh home/dot_claude/modify_private_settings.json | sh home/dot_claude/modify_private_settings.json |
	jq -e --argjson hook "$hook" '.hooks.PreToolUse == [{"matcher":"Edit","hooks":[{"type":"command","command":"mine"}]}, $hook]' >/dev/null
printf ' \t\n' | sh home/dot_claude/modify_private_settings.json | jq -es 'length == 1 and .[0].sandbox.enabled' >/dev/null
if echo '{} {}' | sh home/dot_claude/modify_private_settings.json >/dev/null 2>&1; then exit 1; fi
mv "$tmp/.claude" "$tmp/shared"
ln -s "$tmp/shared" "$tmp/.claude"
if sh agents/install.sh >/dev/null 2>&1; then exit 1; fi
test -L "$tmp/.claude"
mkdir -p "$tmp/copy/claude" "$tmp/copy/home/dot_claude"
cp claude/policy-check.sh claude/policy-baseline.json "$tmp/copy/claude/"
sed '/"name": "GH_TOKEN"/s/"deny"/"allow"/' home/dot_claude/modify_private_settings.json >"$tmp/copy/home/dot_claude/modify_private_settings.json"
if sh "$tmp/copy/claude/policy-check.sh" 2>/dev/null; then
	echo "policy check accepted a credential allow"
	exit 1
fi
printf '%s' '{"sandbox":{"credentials":{"envVars":[{"name":"GH_TOKEN","mode":"deny"},{"name":"GH_TOKEN","mode":"allow"}]}}}' |
	sh home/dot_claude/modify_private_settings.json |
	jq -e '[.sandbox.credentials.envVars[]|select(.name=="GH_TOKEN").mode]==["deny"]' >/dev/null
echo "agents: ok"
unlink "$HOME/.claude"
mv "$tmp/shared" "$tmp/.claude"
echo 'personal instructions' >"$HOME/.agents/AGENTS.md"
if sh agents/install.sh >/dev/null 2>&1; then exit 1; fi
grep -qx 'personal instructions' "$HOME/.agents/AGENTS.md"
cp home/dot_agents/AGENTS.md "$HOME/.agents/AGENTS.md"
printf '#!/bin/sh\nexit 0\n' >"$tmp/bin/agy"
echo 'prefix_rule(pattern=["sample"], decision="allow")' >>"$HOME/.codex/rules/default.rules"
if sh agents/doctor.sh >"$tmp/result"; then exit 1; fi
grep -q default.rules "$tmp/result"
# The doctor reports missing GitHub rules, and the preflight protects local edits to them.
mv "$HOME/.codex/rules/github.rules" "$tmp/github.rules"
if sh agents/doctor.sh >"$tmp/result"; then exit 1; fi
grep -q github.rules "$tmp/result"
mv "$tmp/github.rules" "$HOME/.codex/rules/github.rules"
sh agents/install.sh --preflight
echo '# local edit' >>"$HOME/.codex/rules/github.rules"
if sh agents/install.sh --preflight 2>"$tmp/result"; then exit 1; fi
grep -q github.rules "$tmp/result"
