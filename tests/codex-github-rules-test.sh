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
for command in fetch pull push ls-remote; do expect allow git "$command" example; done
for command in update show prune; do expect allow git remote "$command"; done
for command in update status sync; do expect allow git submodule "$command"; done
for command in view list status diff checks create edit comment review ready close reopen checkout update-branch; do
	expect allow gh pr "$command"
done
for command in view list status create edit comment close reopen develop; do expect allow gh issue "$command"; done
for command in view list watch rerun cancel; do expect allow gh run "$command"; done
for group in workflow release repo label cache ruleset; do
	for command in view list; do expect allow gh "$group" "$command"; done
done
for command in api search status; do expect allow gh "$command"; done
for flag in --force -f --force-with-lease --mirror --delete -d; do expect prompt git push "$flag"; done
for command in token git-credential; do expect forbidden gh auth "$command"; done
for flag in -t --show-token; do expect forbidden gh auth status "$flag"; done
for command in gist ssh-key gpg-key; do expect forbidden gh "$command" list; done
for command in set import; do expect forbidden gh alias "$command"; done
for command in extension extensions ext; do expect forbidden gh "$command" install example; done
# The safety rules still win.
expect forbidden gh pr merge 1
expect forbidden git reset --hard
# Other spellings of a banned command get no grant.
expect none gh -R owner/repo pr merge 1
expect none gh pr -R owner/repo merge 1
expect none gh auth status --hostname example --show-token
expect none gh auth status --show-token=true
expect none gh extension exec example
# Commands that run a shell, publish, or write anywhere on disk get no grant.
expect none git submodule foreach id
expect none git clone example
expect none gh repo clone example
expect none gh repo create example --public
expect none gh repo delete example
expect none gh repo deploy-key add example
expect none gh release new v1
expect none gh release download v1
expect none gh run download 1
expect none gh workflow run example
expect none gh secret list
expect none gh config set pager example
# Everything else keeps the sandbox.
expect none git status
expect none git remote add example
expect none npm install
echo "Codex GitHub rules: ok"
