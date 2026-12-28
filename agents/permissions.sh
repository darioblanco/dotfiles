#!/bin/sh
# Inventory default homes only. Never print local rules, tool names or command text.
set -eu
if [ "${CODEX_HOME:-$HOME/.codex}" != "$HOME/.codex" ] ||
	[ "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" != "$HOME/.claude" ]; then
	echo 'Use the default agent homes for this inventory.' >&2
	exit 1
fi
rules="$HOME/.codex/rules"
private=0
for file in "$rules"/*.rules; do
	case "$file" in "$rules/default.rules" | "$rules/safety.rules" | "$rules/github.rules") continue ;; esac
	if [ -f "$file" ]; then private=$((private + 1)); fi
done
generated=0
if [ -f "$rules/default.rules" ]; then
	generated=$(awk '/^prefix_rule\(pattern=\[.*\], decision="allow"\)$/ {n++} END {print n+0}' "$rules/default.rules")
fi
echo "Codex: $private private rule files retained, $generated generated grants reset on apply"
inventory() {
	if [ ! -f "$2" ]; then
		echo "$1: no settings file"
		return
	fi
	counts=$(jq -ers '
	  def count_rules:
	    if . == null then 0
	    elif type == "array" and all(.[]; type == "string") then length
	    else error("invalid rules") end;
	  if length == 1 and (.[0] | type == "object") then .[0].permissions
	  else error("invalid settings") end |
	  if . == null or type == "object" then
	    "\(.allow | count_rules) allow, \(.ask | count_rules) ask, \(.deny | count_rules) deny"
	  else error("invalid permissions") end' "$2" 2>/dev/null) || {
		echo "$1: unreadable or invalid settings" >&2
		exit 1
	}
	echo "$1: $counts"
}
inventory Claude "$HOME/.claude/settings.json"
inventory Antigravity "$HOME/.gemini/antigravity-cli/settings.json"
