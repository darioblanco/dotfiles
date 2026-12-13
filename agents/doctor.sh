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
		file="$base/skills/${dir##*/}/SKILL.md"
		cmp -s "$dir/SKILL.md" "$HOME/$file" || problem "$file"
	done
done
for file in .codex/config.toml .codex/hooks.json .codex/rules/default.rules .codex/rules/safety.rules .claude/settings.json .gemini/antigravity-cli/settings.json; do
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
