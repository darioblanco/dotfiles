#!/bin/sh
# Apply only agent files. Keep the user's existing chezmoi source and Git identity.
set -eu
cd "$(dirname "$0")/.."
if [ "${CODEX_HOME:-$HOME/.codex}" != "$HOME/.codex" ] ||
	[ "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" != "$HOME/.claude" ]; then
	echo "This setup manages default agent homes. Unset custom agent directories first." >&2
	exit 1
fi
# Chezmoi may replace a symlinked directory rather than merge the files it points to.
for path in .agents .agents/skills .claude .claude/skills .claude/settings.json \
	.codex .codex/hooks.json .codex/config.toml .codex/rules .codex/rules/default.rules \
	.gemini .gemini/config .gemini/config/skills .gemini/antigravity-cli .gemini/antigravity-cli/settings.json; do
	if [ -L "$HOME/$path" ]; then
		echo "Resolve the symlink at ~/$path before applying agent settings." >&2
		exit 1
	fi
done
check_link() {
	if [ -e "$1" ] || [ -L "$1" ]; then
		if [ "$(readlink "$1")" != "$2" ]; then
			echo "Reconcile your existing $1 before creating the shared link." >&2
			exit 1
		fi
	fi
}
# A first apply can silently replace files unknown to chezmoi.
for source in home/dot_agents/AGENTS.md home/dot_agents/skills/*/SKILL.md \
	home/dot_claude/rules/sandbox.md home/dot_codex/rules/safety.rules home/dot_codex/rules/github.rules \
	home/dot_claude/executable_statusline.sh; do
	relative=${source#home/dot_}
	file="$HOME/.${relative%/*}/${relative##*/}"
	case "$file" in */executable_statusline.sh) file="$HOME/.claude/statusline.sh" ;; esac
	if [ -L "$file" ] || [ -L "${file%/*}" ]; then
		echo "Resolve the link at $file or its parent." >&2
		exit 1
	fi
	if [ -e "$file" ] && ! cmp -s "$source" "$file"; then
		prior=$(chezmoi state get --bucket=entryState --key="$file" 2>/dev/null | jq -r '.contentsSHA256')
		if [ -z "$prior" ] || [ "$prior" != "$(shasum -a 256 "$file" | cut -d' ' -f1)" ]; then
			echo "Reconcile local changes in $file before applying." >&2
			exit 1
		fi
	fi
done
for file in .claude/CLAUDE.md .codex/AGENTS.md .gemini/AGENTS.md; do
	check_link "$HOME/$file" "$HOME/.agents/AGENTS.md"
done
for dir in home/dot_agents/skills/*; do
	target="$HOME/.agents/skills/${dir##*/}"
	if [ -L "$target" ]; then
		echo "Resolve the shared skill link at $target first." >&2
		exit 1
	fi
	for base in .claude/skills .gemini/config/skills; do
		check_link "$HOME/$base/${dir##*/}" "$target"
	done
done
if [ "${1-}" = --preflight ]; then exit 0; fi
if [ "${1-}" != --rex-only ]; then
	command -v jq >/dev/null
	chezmoi apply --no-tty --source "$PWD" "$HOME/.agents" "$HOME/.codex" "$HOME/.claude" "$HOME/.gemini"
fi
if command -v rex >/dev/null; then
	rex skill setup --agent codex --agent claude
else
	echo 'Open Rex and run make install-agents in a Rex terminal to enable the skill and hooks.'
fi
