#!/bin/sh
# Install one sweep: git-worktree-sweep or docker-sweep.
# Use a separate source tree. Normal dotfile updates never install or replace the sweeps.
set -eu
cd "$(dirname "$0")/.."
name=${1:-git-worktree-sweep}
source=sweep/dot_local/bin/executable_$name
target="$HOME/.local/bin/$name"
if [ ! -f "$source" ]; then
	echo "There is no sweep named $name." >&2
	exit 64
fi
for path in .local .local/bin; do
	if [ -L "$HOME/$path" ] || { [ -e "$HOME/$path" ] && [ ! -d "$HOME/$path" ]; }; then
		echo "Resolve conflicting directories before installing the sweep." >&2
		exit 1
	fi
done
if [ -L "$target" ] || { [ -e "$target" ] && [ ! -f "$target" ]; }; then
	echo "Resolve the conflict at $target before installing the sweep." >&2
	exit 1
fi
if [ -e "$target" ] && ! cmp -s "$source" "$target"; then
	prior=$(chezmoi state get --bucket=entryState --key="$target" 2>/dev/null | jq -r '.contentsSHA256')
	if [ -z "$prior" ] || [ "$prior" != "$(shasum -a 256 "$target" | cut -d' ' -f1)" ]; then
		echo "Reconcile local sweep edits before updating." >&2
		exit 1
	fi
fi
mkdir -p "$HOME/.local/bin"
# The checks above protect local edits. Without --force, chezmoi stops to ask when its last copy is gone.
chezmoi apply --force --no-tty --source "$PWD/sweep" "$target"
