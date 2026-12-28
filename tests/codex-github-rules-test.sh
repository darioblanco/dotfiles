#!/bin/sh
# Ask the real Codex CLI for each decision. It starts no session and runs no listed command.
set -eu
cd "$(dirname "$0")/.."
rules=home/dot_codex/rules
expect() {
	want=$1
	shift
	got=$(codex execpolicy check --rules "$rules/github.rules" --rules "$rules/safety.rules" -- "$@" |
		jq -r '.decision // "none"')
	[ "$got" = "$want" ] || {
		echo "Expected $want, got $got: $*" >&2
		exit 1
	}
}
for command in fetch pull push clone ls-remote submodule; do expect allow git "$command" example; done
for command in update show prune; do expect allow git remote "$command"; done
expect allow gh pr view 1
expect allow gh pr create --fill
expect allow gh auth status
for flag in --force -f --force-with-lease --mirror --delete -d; do expect prompt git push "$flag"; done
for command in secret variable; do expect prompt gh "$command" list; done
for command in delete edit archive rename; do expect prompt gh repo "$command"; done
for command in create delete edit upload; do expect prompt gh release "$command"; done
for command in token git-credential; do expect forbidden gh auth "$command"; done
for flag in -t --show-token; do expect forbidden gh auth status "$flag"; done
for command in gist ssh-key gpg-key; do expect forbidden gh "$command" list; done
for command in set import; do expect forbidden gh alias "$command"; done
for command in extension extensions ext; do expect forbidden gh "$command" install example; done
# The safety rules still win over the broad allow.
expect forbidden gh pr merge 1
expect forbidden git reset --hard
# Everything else keeps the sandbox.
expect none git status
expect none git remote add example
expect none npm install
echo "Codex GitHub rules: ok"
