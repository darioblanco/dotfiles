#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
merge=home/dot_codex/modify_private_config.toml
check() {
	[ "$(printf '%s\n' "$1" | grep -Fxc "$2")" = 1 ] || {
		echo "Expected once: $2" >&2
		exit 1
	}
}
for input in '' 'sandbox_mode = "danger-full-access"
approval_policy="never"
approvals_reviewer = "user"
[features]
hooks = true'; do
	result=$(printf '%s\n' "$input" | sh "$merge")
	check "$result" 'approvals_reviewer = "auto_review"'
	check "$result" 'approval_policy = "on-request"'
	check "$result" 'sandbox_mode = "workspace-write"'
	check "$result" 'forced_login_method = "chatgpt"'
	[ "$(printf '%s\n' "$result" | sh "$merge")" = "$result" ]
done
check "$result" 'hooks = true'
if printf 'default_permissions = ":workspace"\n' | sh "$merge" >/dev/null 2>&1; then
	exit 1
fi
grep -q 'decision="forbidden"' home/dot_codex/rules/safety.rules
if grep -q 'decision="allow"' home/dot_codex/rules/safety.rules; then
	exit 1
fi
for rule in '["gh", "pr", "merge"]' '["git", "reset", "--hard"]' '["git", ["clean", "restore"]]' \
	'["git", "checkout", ["--", "."]]' '["git", "stash", ["drop", "clear"]]'; do
	grep -Fqx "prefix_rule(pattern=$rule, decision=\"forbidden\")" home/dot_codex/rules/safety.rules
done
tools='[apps.example.tools."example.edit"]
approval_mode = "approve"
enabled = true
[mcp_servers.demo.tools.edit]
approval_mode = "approve"
[apps.demo.tools.delete]
approval_mode = "prompt"
[other]
approval_mode = "approve"'
clean=$(printf '%s\n' "$tools" | sh "$merge")
check "$clean" 'approval_mode = "approve"'
check "$clean" 'approval_mode = "prompt"'
check "$clean" 'enabled = true'
[ "$(printf '%s\n' "$clean" | sh "$merge")" = "$clean" ]
rules=home/dot_codex/rules/modify_private_default.rules
keep='# Codex grants expire on chezmoi apply.
prefix_rule(pattern=["tool"], decision="forbidden")
prefix_rule(pattern=["other"], decision="prompt")
# local note'
[ "$(printf '%s\nprefix_rule(pattern=["tool", "read"], decision="allow")\n' "$keep" | sh "$rules")" = "$keep" ]
# Codex appends a grant after every cleanup. Repeated applies must never ask
# whether to overwrite a file recreated outside chezmoi.
(
	HOME=$(mktemp -d)
	export HOME
	trap 'rm -rf "$HOME"' EXIT
	mkdir -p "$HOME/source"
	cp "$rules" "$HOME/source/modify_private_default.rules"
	for round in 1 2 3; do
		chezmoi apply --source "$HOME/source" --no-tty "$HOME/default.rules"
		[ "$(cat "$HOME/default.rules")" = '# Codex grants expire on chezmoi apply.' ]
		printf 'prefix_rule(pattern=["tool%s"], decision="allow")\n' "$round" >>"$HOME/default.rules"
	done
)
if printf '[approval_policy.granular]\nrules = true\n' | sh "$merge" >/dev/null 2>&1; then
	echo "Expected conflicting table to fail" >&2
	exit 1
fi
commented=$(
	sh "$merge" <<'TOML'
[apps.demo.tools.write]
approval_mode = "approve" # saved
[mcp_servers.demo.tools.edit]
approval_mode = 'approve'
[apps.demo.tools.read]
approval_mode = 'prompt' # explicit
TOML
)
check "$commented" "approval_mode = 'prompt' # explicit"
if printf '%s\n' "$commented" | grep -q 'approve[^a-z]'; then
	echo "Found saved approval" >&2
	exit 1
fi
example=$(
	cat <<'TOML'
developer_instructions = """
[approval_policy.granular]
[apps.example.tools.edit]
approval_mode = "approve"
"""
note = "quoted" # """
other = '''
[approval_policy.granular]
'''
TOML
)
rendered=$(printf '%s\nsandbox_mode = "read-only"\n' "$example" | sh "$merge")
[ "$(printf '%s\n' "$rendered" | tail -n +5)" = "$example" ]
echo "Codex policy: ok"
if printf 'approval_policy = """\non-request"""\n' | sh "$merge" >/dev/null 2>&1; then
	echo 'Expected unsafe multiline replacement to fail'
	exit 1
fi
for grant in 'apps.demo.tools.edit.approval_mode = "approve"' '[mcp_servers."a.b"]
tools."write".approval_mode = "approve"' '[ apps . demo . tools . edit ]
approval_mode = "approve"'; do
	if printf '%s\n' "$grant" | sh "$merge" | grep -q '"approve"'; then exit 1; fi
done
