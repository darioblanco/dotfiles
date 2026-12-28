#!/bin/sh
# Keep credentials, account names and config contents out of the report.
set -eu
cd "$(dirname "$0")/.."
sh agents/install.sh --preflight
case "${AGENT:-all}" in
all | codex | claude | agy) ;;
*)
	echo "Choose AGENT=codex, claude, agy or all." >&2
	exit 1
	;;
esac
bad=0
problem() {
	printf 'Check %s\n' "$1"
	bad=1
}
for tool in jq chezmoi git; do
	command -v "$tool" >/dev/null || problem "$tool installation"
done
[ "$bad" -eq 0 ] || exit 1
for file in .agents/AGENTS.md .claude/CLAUDE.md .codex/AGENTS.md .gemini/AGENTS.md; do
	cmp -s home/dot_agents/AGENTS.md "$HOME/$file" || problem "$file"
done
for dir in home/dot_agents/skills/*; do
	for base in .agents .claude .gemini/config; do
		skill="$base/skills/${dir##*/}"
		# Compare every file: a planted script beside an unchanged SKILL.md must show up. Links could
		# change later, and only Finder's own .DS_Store files are harmless.
		if ! diff -rq -x .DS_Store "$dir" "$HOME/$skill" >/dev/null 2>&1 ||
			[ -n "$(find "$HOME/$skill/" \( -type l -o -name .DS_Store ! -type f \) 2>/dev/null)" ]; then
			problem "$skill (differs from the repo: review it, delete extra files, then run make install-agents)"
		fi
	done
done
# List skills from elsewhere without failing, since local ones are legitimate.
for base in .agents .claude .codex .gemini/config; do
	for path in "$HOME/$base"/skills/* "$HOME/$base"/skills/.[!.]* "$HOME/$base"/skills/..?*; do
		[ -e "$path" ] || [ -L "$path" ] || continue
		name=${path##*/}
		# Rex and the agents write these folders. Their contents are not checked here.
		case "$base/$name" in
		.agents/rex | .agents/synced | .agents/.trash | .claude/rex | .claude/synced | .codex/.system) continue ;;
		esac
		if [ "$name" = .DS_Store ] && [ -f "$path" ] && [ ! -L "$path" ]; then continue; fi
		if [ "$base" = .agents ]; then
			[ ! -d "home/dot_agents/skills/$name" ] || continue
		else
			[ "$(readlink "$path")" != "$HOME/.agents/skills/$name" ] || continue
		fi
		# A name could hold escape sequences that hide its own line.
		printf 'Skill not from this repo: ~/%s\n' "$(printf '%s' "$base/skills/$name" | tr '[:cntrl:]' '?')"
	done
done
for file in .codex/config.toml .codex/hooks.json .codex/rules/default.rules .codex/rules/safety.rules .codex/rules/github.rules .claude/settings.json .gemini/antigravity-cli/settings.json; do
	chezmoi verify --source "$PWD" "$HOME/$file" >/dev/null 2>&1 || problem "$file (run make install-agents)"
done
if command -v rex >/dev/null; then
	rex skill status --json 2>/dev/null | jq -e '
	  [.harnesses[] | select(.id=="codex" or .id=="claude") |
	    select(([.items[] | select(.state=="current") | .kind] | sort) == ["hook","skill"]) | .id]
	  | sort == ["claude","codex"]' >/dev/null || problem 'rex skill status'
else
	problem 'Rex CLI (open a Rex terminal)'
fi
check_login() {
	if ! command -v "$1" >/dev/null; then
		problem "$1 installation"
	elif "$@" >/dev/null 2>&1; then
		echo "$1 login available"
	else
		problem "$1 login"
	fi
}
if [ "${AGENT:-all}" = all ] || [ "$AGENT" = codex ]; then
	if command -v codex >/dev/null && ! codex features list >/dev/null 2>&1; then
		problem "Codex configuration (codex features list)"
	fi
	check_login codex login status
fi
if [ "${AGENT:-all}" = all ] || [ "$AGENT" = claude ]; then check_login claude auth status; fi
if [ "${AGENT:-all}" = all ] || [ "$AGENT" = agy ]; then check_login agy login --status; fi
[ "$bad" -eq 0 ] || exit 1
echo 'Agent settings, skills, Rex hooks and selected logins are ready.'
