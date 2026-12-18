#!/bin/sh
# Use a separate source tree. Normal dotfile updates never install or replace observers.
set -eu
cd "$(dirname "$0")/.."
for path in .local .local/bin .local/share .local/share/agent-report; do
	if [ -L "$HOME/$path" ] || { [ -e "$HOME/$path" ] && [ ! -d "$HOME/$path" ]; }; then
		echo "Resolve conflicting report directories before installing." >&2
		exit 1
	fi
done
for file in report/dot_local/share/agent-report/*.py report/dot_local/bin/executable_agent-report; do
	case "$file" in
	*/executable_agent-report) target="$HOME/.local/bin/agent-report" ;;
	*) target="$HOME/.local/share/agent-report/${file##*/}" ;;
	esac
	if [ -L "$target" ] || { [ -e "$target" ] && [ ! -f "$target" ]; }; then exit 1; fi
	if [ -e "$target" ] && ! cmp -s "$file" "$target"; then
		prior=$(chezmoi state get --bucket=entryState --key="$target" 2>/dev/null | jq -r '.contentsSHA256')
		if [ -z "$prior" ] || [ "$prior" != "$(shasum -a 256 "$target" | cut -d' ' -f1)" ]; then
			echo "Reconcile local report edits before updating." >&2
			exit 1
		fi
	fi
done
mkdir -p "$HOME/.local/bin" "$HOME/.local/share"
chezmoi apply --no-tty --source "$PWD/report" "$HOME/.local/bin/agent-report" "$HOME/.local/share/agent-report"
