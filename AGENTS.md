# Agent instructions

This repo bootstraps the owner's macOS machines for terminal-first, agent-assisted development.
It is **public**. `CLAUDE.md` imports this file.

## Hard rules

- **No personal data.** Never commit names, email addresses, hostnames, machine names, IPs,
  usernames, employer or client names, internal URLs, tokens, keys, `authorized_keys` entries,
  or paths that reveal any of them (the LICENSE copyright line excepted). Personal values are chezmoi prompts
  (`home/.chezmoi.toml.tmpl`, answers stored only in `~/.config/chezmoi/chezmoi.toml`) or
  untracked local files (`~/.zshrc.local`, `~/.config/git/local`, `~/.ssh/config.d/`).
  CI fails on anything email-like and runs gitleaks.
- **No AI attribution.** No `Co-Authored-By` trailers or "Generated with" lines in commits or
  PRs. A global commit-msg hook strips them anyway.
- Keep installs repeatable. Never invoke sudo, install a runtime or change system settings.
- Keep the Brewfile limited to common tools. Agents and project stacks are user choices.
- Preserve the sandbox, credential denies and approval rules. Run `sh claude/policy-check.sh`
  before updating the policy baseline. Never weaken it to pass a check.
- Keep instructions shared under `home/dot_agents`. Use the native Rex CLI for its hooks
  and skills. Keep project details and private checkpoints out of shared defaults.
- Use chezmoi modify scripts for settings. Test preservation of local keys, second runs,
  permissions and conflicting files with an isolated home.
- Run `make check`, `brew bundle check --no-upgrade --file=Brewfile` and a private-data
  check before committing. Preview optional dotfiles with `make diff`.
- `make lint` runs `tests/git-worktree-sweep-test.sh`, which needs to see other processes. Run it
  outside an agent sandbox.
- Use Conventional Commits and a feature branch with a PR. Never force-push main.

## Public CI

Use GitHub-hosted runners, read-only permissions and pinned actions. Keep personal
runners, credentials, usage data and live model execution out of CI. Review every
workflow diff, including dependency updates, before updating the SHA256 digest
in `tests/test_workflows.py`. Compute it with `shasum -a 256 .github/workflows/check.yaml`.
The digest catches drift. A change to the workflow could also change or skip the
test, so enforce isolation separately in repository settings.
