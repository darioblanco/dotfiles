# A personal software factory on macOS

Give an agent an outcome, a way to prove it and a limit on what it may change.
Use a repository for project knowledge, [Rex](https://www.superlogical.com/rex) for
sessions and a private checkpoint for work that crosses sessions. One agent can run
the whole example below.

## Start small

Install the Apple Command Line Tools (`xcode-select --install`), [Homebrew](https://brew.sh)
and [Rex](https://www.superlogical.com/rex/docs/installation). Pick one CLI from
[Codex](https://developers.openai.com/codex/cli/), [Claude Code](https://code.claude.com/docs/en/setup)
or [Antigravity](https://antigravity.google/docs/cli/). Sign in with the account you intend to use.
Clone your fork and open its directory in Rex.

Read [the defaults](home/dot_agents/AGENTS.md) and [the permissions](#permissions) first.
Back up local agent files. This is a shared profile for all three clients, even if you
install only one CLI. It assumes the default home directories and subscription logins.

```sh
make install
make doctor AGENT=codex
```

- The [Brewfile](Brewfile) installs chezmoi and jq for settings, Git for worktrees,
  gh for reviews and ripgrep for search. Homebrew resolves their dependencies.
  Bring your own project runtimes, editors, containers and apps.
- `make install-agents` skips Homebrew. It applies only `~/.agents`, `~/.codex`,
  `~/.claude` and `~/.gemini` from this checkout. It leaves shell files, Git identity
  and the configured chezmoi source alone. If a local file conflicts, reconcile it
  before retrying. An uninitialized chezmoi configuration can produce a template warning.
- Run the installer in Rex to register its native skills and hooks. Check `rex skill status`
  and review the hook in Codex with `/hooks`. Restart existing agents to load changes.
- Use `AGENT=claude` or `AGENT=agy` to select another login check. Omit it to check all
  three. The doctor checks shared settings and Rex integration in every case. It
  does not send a task to a model.

## Try a goal you can verify

In a disposable directory with Python 3, create a small parser and a passing test.
The last line simulates someone adding an uncommitted test while you were away.

```sh
mkdir parser-demo
cd parser-demo
git init -b main
printf 'def parse(text):\n    return int(text)\n' >parser.py
cat >test_parser.py <<'PYTHON'
import unittest
from parser import parse

class TestParser(unittest.TestCase):
    def test_existing(self):
        self.assertEqual(parse("7"), 7)
PYTHON
python3 -B -m unittest
git add parser.py test_parser.py
git commit -m "test: record valid parser behavior"
git switch -c fix/parser
printf '\n    def test_negative(self):\n        self.assertEqual(parse("-2"), -2)\n' >>test_parser.py
```

Start the agent here. Give it this goal. Try interrupting after the regression test
and asking a new session to resume using the checkpoint.

```text
Use run-goal. Return None for "", "12x" and "1.5". Preserve integer results
and existing local edits. Show a failing assertion first. Finish with
python3 -B -m unittest and inspect the diff. Keep a checkpoint in .git/progress.md.
Limit the run to six test invocations. Work locally. No commits or network access.
```

Check the outcome yourself. Both valid inputs should still pass, all three invalid
values should return None and the unstaged negative test should survive. Inspect
`git diff` and `git status --short`. A successful task leaves the publishing decision with you.

## Work in Rex

Use one session per goal. Give each writer a separate worktree. A second tab shares
the same files until you set a different working directory. Keep a single coordinator
responsible for integration and publication.

```sh
# Start in the repository. The CLI returns IDs for the new session and terminal.
rex new parser -c "$PWD" --window implement -- codex
# Inside that Rex session, run a finite check without stealing focus.
rex run -s "$REX_SESSION" -c "$PWD" --focus=false --wait --label checks -- make check
# Open a second tab for inspection in the same repository.
rex window new -s "$REX_SESSION" inspect -c "$PWD" --focus=false --keep-open -- git status -sb
```

Use the session picker to return from another device. Check `rex whoami --json` before
targeting a pane, and use the IDs from `rex window ls -s "$REX_SESSION" --json`.
A timeout can leave a running command. Inspect the tab before retrying. Keep Remote
Control off unless you need app actions. Agent access to Rex can run commands as you.
Never use a terminal to bypass an agent's sandbox or to type into an unrelated session.

The [official Rex skill](https://www.superlogical.com/rex/docs/automate/agent-skill)
loads its guide from the installed CLI. `rex skill status` checks the hooks. Run
`make install-agents` again after installing Rex or adding an agent. The installer
preserves the session naming preference. For Antigravity, ask it to read `rex skill show`
inside a Rex terminal. No custom agent daemon is required.

### Run a goal in any repository

Use the built-in `/goal` command in [Codex](https://developers.openai.com/cookbook/examples/codex/using_goals_in_codex),
[Claude Code](https://code.claude.com/docs/en/commands) or [Antigravity](https://antigravity.google/docs/commands/goal/). This works with your normal login.
Start with one session. A goal directs work across turns. It does not schedule a graph by itself.

Define the outcome, checks, budget and what may be published. Let the agent choose
reversible steps. For example, enter this in the agent session.

```text
/goal Fix malformed input handling in the parser. The malformed-input test must pass and existing valid
inputs must produce identical output. Run the full suite. Work locally. Stop before publishing.
Use run-goal. Stop after two retries without new evidence. Report any remaining blockers together.
```

| Task | Needs | Evidence |
| --- | --- | --- |
| A. Reproduce the malformed input | None | A failing regression assertion |
| B. Record valid inputs | None | Baseline output on the starting revision |
| C. Fix the parser | A, B | Regression passes and baseline is unchanged |
| D. Verify the integrated change | C | Clean full suite and review of the final diff |

Run A and B independently where permitted. Give each writer a separate
worktree. Integrate both revisions before starting C. Run D on the combined revision.
If A or B changes, repeat C and D. For a small change, use the same order in one session.

Keep a private checkpoint with each task’s input revisions, result, checks and next action.
On resume, compare it with the current diff and remote state. Set a time or retry limit.
Use repository rules for review and publication. Recheck approval and CI on the exact
revision before publishing dependent work. Keep credentials and publishing tools out
of workers that read untrusted inputs. See [Anthropic’s guidance on long-running agents](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents).

## What belongs where

| Scope | Responsibility |
| --- | --- |
| Computer | Shared [instructions](home/dot_agents/AGENTS.md), sandbox preferences, CLI logins and [skills](home/dot_agents/skills) |
| Project | Build and test commands, version pins, architecture, review rules and CI |
| Goal | Acceptance examples, allowed side effects, time or retry budget, current evidence |
| Operator | Decisions about paid resources, credentials, destructive actions and publication |

Start with one writer. Add a second only when its input is stable and its files are
independent. Worktrees share Git data and can still share databases, ports and credentials.
Give concurrent tests separate local resources. Remove worktrees manually after inspecting
ignored files. This setup has no background scheduler or automatic worktree deletion.

Measure how often you intervene, how often a resumed task repeats work and whether an
independent check catches wrong results. When a step keeps failing, improve the test or
the environment first. Keep a global rule only if it helps across projects.

## Permissions

- [Codex](home/dot_codex/modify_private_config.toml) uses workspace writes, on-request
  approvals, automatic review and ChatGPT login. Applying resets generated allow entries
  in `default.rules` and ordinary saved tool approvals. Inspect custom profiles, other
  rules and integrations separately. An explicit local rule can still grant broad access.
- [Claude Code](home/dot_claude/modify_private_settings.json) requests Auto mode and
  enables the sandbox. Review excluded commands carefully. Git network operations,
  GitHub, cloud and container tools can run outside the sandbox with your credentials.
  The merge preserves local additions. Review your own allowed hosts and hooks.
- [Antigravity](home/dot_gemini/antigravity-cli/modify_private_settings.json) enables
  the terminal sandbox and keeps an existing strict permission preference. Auto mode
  can read outside the repository. Availability depends on your account.
- These settings reduce routine interruptions. Commands may still need review or be
  denied. For untrusted code, use a separate environment without credentials or access
  to your terminal sessions. Never publish a private checkpoint or a tool transcript.

## Optional personal dotfiles

If you want chezmoi to manage your shell, SSH and Git settings too, inspect `home/`
first. This changes your configured source and asks for Git identity. Use a public
no-reply address for public commits. Keep personal packages in your own Brewfile
outside the clone. Existing apps are left installed.

```sh
chezmoi init --source "$PWD"
make diff
make apply
```

Use `~/.zshenv.local`, `~/.zshrc.local`, `~/.config/git/local` and `~/.ssh/config.d/` for local settings.
Optional configs for Ghostty, Starship, Atuin, lazygit and SwiftBar install no apps.
Use `make install-agents` again after updating the checkout.

## Contributing

Run `make lint` with ShellCheck, shfmt and actionlint installed alongside the base
tools. `make check` also validates Ghostty and the skills with Claude Code. CI checks
privacy and secrets. Never commit login state, hook output or real machine settings.
