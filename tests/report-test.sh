#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" XDG_CONFIG_HOME="$tmp/.config" XDG_DATA_HOME="$tmp/.local/share"
unset CODEX_HOME CLAUDE_CONFIG_DIR
mkdir -p "$HOME/.local/share"
echo 'preserve' >"$HOME/.local/share/agent-report"
if sh agents/install-report.sh >/dev/null 2>&1; then exit 1; fi
grep -qx 'preserve' "$HOME/.local/share/agent-report"
unlink "$HOME/.local/share/agent-report"
sh agents/install-report.sh
sh agents/install-report.sh
test ! -e "$HOME/.codex"
test ! -e "$HOME/.claude"
"$HOME/.local/bin/agent-report" --days 7 | grep -q 'Collection off'
test ! -e "$HOME/.local/state/agent-report"
echo 'local edits' >>"$HOME/.local/bin/agent-report"
if sh agents/install-report.sh >/dev/null 2>&1; then exit 1; fi
echo 'Optional report installation: ok'
