# A personal software factory on macOS

Give a coding agent a goal, a test you trust and a clear limit on what it may change.
Let it choose the steps. A second session should be able to pick up the work and
verify the result without asking you to reconstruct the first conversation.

This repository shares [engineering defaults](home/dot_agents/AGENTS.md) and
[skills](home/dot_agents/skills) across Codex, Claude Code and Antigravity CLI.
[Rex](https://www.superlogical.com/rex) keeps terminal sessions together.
You can [try the workflow](#try-one-goal) with one agent before installing anything here.

## Install the shared setup

1. Install the Apple Command Line Tools (`xcode-select --install`), [Homebrew](https://brew.sh)
   and [Rex](https://www.superlogical.com/rex/docs/installation).
2. Install and sign in to [Codex](https://developers.openai.com/codex/cli/),
   [Claude Code](https://code.claude.com/docs/en/setup) or
   [Antigravity CLI](https://antigravity.google/docs/cli/). One is enough.
3. Clone this repository using the URL under **Code**. Open a shell in Rex at the
   root of the clone. Read [Permissions](#permissions) and back up your agent files.

**The installer writes settings for all three clients.** It expects their default
home directories. It leaves your shell, Git identity and existing chezmoi source alone.

```sh
make install
make doctor AGENT=codex
```

Choose `AGENT=claude` or `AGENT=agy` for another CLI. Omitting `AGENT` checks all three.
The doctor checks shared files, both Rex integrations and the selected login.
It fails if a shared skill has extra or changed files, and lists skills that don't come
from this repo. Remove any you don't recognize. It doesn't inspect the folders that Rex and
the agents write themselves (`rex`, `synced`, `.system`, `.trash`).
It makes no model request. Review the Rex hook in Codex with `/hooks` and restart
existing agents so they load the changes.

The [Brewfile](Brewfile) installs chezmoi, jq, Git, gh and ripgrep. If you have those,
use `make install-agents` to skip Homebrew. Run it again after updating the checkout.
If it reports a conflict, compare your local file with the source under `home/`
and keep any personal changes before retrying.

## Try one goal

Run this in a shell with Python 3 and Git. The example uses a temporary repository
and stages a baseline so you can inspect the agent's changes without a first commit.
The final line adds someone else's unfinished edit.

```sh
demo=$(mktemp -d) || exit 1
cd "$demo" || exit 1
git init -b main
printf 'progress.md\n__pycache__/\n' >.gitignore
printf 'def parse(text):\n    return int(text)\n' >parser.py
cat >test_parser.py <<'PYTHON'
import unittest
from parser import parse

class TestParser(unittest.TestCase):
    def test_existing(self):
        self.assertEqual(parse("7"), 7)
PYTHON
git add .gitignore parser.py test_parser.py
printf '\n    def test_negative(self):\n        self.assertEqual(parse("-2"), -2)\n' >>test_parser.py
```

Run `python3 -B -m unittest`. Both tests should pass. Start `codex`, `claude` or
`agy` in this directory. Paste the following as a normal request. If you installed
the shared skills, ask the agent to use [run-goal](home/dot_agents/skills/run-goal/SKILL.md).

```text
Make parse return None for "", "12x" and "1.5". Preserve valid integers and
the existing unstaged edit. Add a regression test and show it failing before
fixing the parser. Finish with python3 -B -m unittest and inspect git diff.
Record the goal, checks, remaining budget and next step in progress.md.
Use at most six test runs. No network, staging, commits or publishing.
```

To test recovery, interrupt after the failing test and checkpoint. Open another
session in the same directory and ask it to resume from `progress.md`, compare
the checkpoint with the current diff and continue within the remaining budget.
Keep secrets out of the checkpoint. Git ignores it, but local tools can read it.

Check the result independently from the shell.

```sh
(
set -e
python3 -B -m unittest
python3 -B - <<'PYTHON'
from parser import parse
assert [parse(s) for s in ("7", "-2", "", "12x", "1.5")] == [7, -2, None, None, None]
PYTHON
git diff
git status --short
)
```

Look for the original negative test and the new regression test in the unstaged
diff. The initial files should still be staged. A passing suite alone would miss
an agent that removed the negative test.

## Take it to a real project

Keep build commands, version pins, fixtures and review requirements in the project.
Write down the outcome, acceptance check, budget and publishing boundary for each
goal. Give the agent room to make reversible decisions inside that boundary.

| Task | Needs | Evidence |
| --- | --- | --- |
| A. Reproduce the bug | Nothing | A failing assertion |
| B. Establish what must stay unchanged | Nothing | Valid outputs on the original code |
| C. Fix the behavior | A and B | Regression passes and valid outputs match |
| D. Verify the combined change | C | Full suite and review of the final diff |

One agent can follow this order. The skill tracks dependencies through instructions
and checkpoints. There is no background scheduler. If an input changes, recheck
the tasks that used it. For longer runs, see [Anthropic's approach to session handoffs](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents).

Add a second writer only when the tasks can change separate files. Use separate Git
worktrees and isolate shared resources such as ports and databases. One coordinator
integrates the changes and checks CI and required reviews on the exact commit before
any authorized merge.

In a Rex shell in the demo directory, run the tests in a new tab and wait
for their exit status without moving focus.

```sh
rex run -s "$REX_SESSION" -c "$PWD" --focus=false --wait --label tests -- python3 -B -m unittest
```

A new pane still shares the files. Check `rex skill status` for Codex and Claude Code.
For Antigravity, use `rex skill show` in Rex. See the [Rex skill guide](https://www.superlogical.com/rex/docs/automate/agent-skill).

## Permissions

- [Codex](home/dot_codex/modify_private_config.toml) uses workspace writes, on-request
  approvals, automatic review and ChatGPT login. Applying resets generated allow entries
  in `default.rules` and ordinary saved tool approvals. Inspect custom profiles, other
  rules and integrations separately. An explicit local rule can still grant broad access.
  The sandbox has no network, so a blocked command fails with `Could not resolve host`.
  [GitHub rules](home/dot_codex/rules/github.rules) let everyday Git network commands and
  `gh` subcommands run outside it with your credentials and without a prompt. `gh pr merge`,
  printed tokens, gists, keys and `gh` extension installs stay blocked. Clones, downloads,
  secrets, releases and repository changes get no grant.
  These rules match only the start of a command, so they catch accidents and not every
  spelling. `git push origin +main`, a later `--force`, `--upload-pack` and `gh api` writes
  get through. Git hooks also run outside the sandbox, including hooks Codex can edit.
  Protect your branches on GitHub, and don't use these rules in repositories you don't trust.
- [Claude Code](home/dot_claude/modify_private_settings.json) requests Auto mode and
  enables the sandbox. Git and GitHub CLI commands run without a prompt (`Bash(git *)`,
  `Bash(gh *)`). It asks before a plain force push, an `--admin` merge, a release, and
  changes that delete, publish or touch secrets, and denies commands that discard work. An ordinary
  merge is allowed: the branch's own rules on GitHub decide whether it goes through. Docker
  asks before `push`, `cp`, `login` and mounts of credentials, the home folder, the disk
  or the Docker socket.
  These rules match the command's text, so they catch accidents and not every spelling.
  Review excluded commands carefully. Git network operations,
  GitHub, cloud and container tools can run outside the sandbox with your credentials.
  They leave it only as a plain command: a [hook](home/dot_claude/hooks/executable_plain-commands.py)
  refuses one wrapped in `cd … &&`, a pipe or a redirection, which would fail as if logged out,
  and says how to run it. The merge preserves local additions
  and removes the rules listed as `retired`. Review your own allowed hosts and hooks.
- [Antigravity](home/dot_gemini/antigravity-cli/modify_private_settings.json) enables
  the terminal sandbox and keeps an existing strict permission preference. Auto mode
  can read outside the repository. In Antigravity's own folder it denies conversations,
  memory, session state and logs, not the built-in skills. It denies writes to its settings
  and asks before writes to the MCP config, which should hold no tokens.
  Availability depends on your account.
- These settings reduce routine interruptions. Commands may still need review or be
  denied. For untrusted code, use a separate environment without credentials or access
  to your terminal sessions. Never publish a private checkpoint or a tool transcript.

### Keep reviewed permissions on one machine

Run `make permissions` before and after applying. It counts entries in the default
user settings without printing commands. It cannot tell which grants are safe, which
project or managed rules apply, or how often a person answered a prompt.

| Client | Private policy that survives another install |
| --- | --- |
| Codex | Put deliberate prefix rules in `~/.codex/rules/local.rules`. Keep this file private. The installer leaves it alone. |
| Claude Code | Review user rules in `/permissions`. The installer unions the `permissions.allow`, `ask` and `deny` arrays in `~/.claude/settings.json`. |
| Antigravity CLI | Edit the same arrays in `~/.gemini/antigravity-cli/settings.json`. The installer preserves them and adds credential denies. |

Beyond the Git and GitHub grants above, start with no extra grants. If a reviewed,
repeatable read keeps interrupting work, first try a connected read tool or one
structured query. Check the full scope of a rule before saving it. A command prefix can
permit additional arguments. Avoid blanket approvals for shells, interpreters, package
managers and authenticated API clients. Keep publishing and destructive operations
behind their existing checks. Remove an exception in its native file when the task ends.
Never commit those files or copy grants between clients.

### Optional weekly report

On macOS, install the report from a reviewed checkout. Installation alone leaves collection
off. Enabling registers user hooks for both Codex and Claude Code and a daily cleanup job.
Review new Codex hooks with `/hooks` and start fresh sessions. Run these commands from a
trusted terminal.

```sh
make install-report
~/.local/bin/agent-report --enable
~/.local/bin/agent-report --days 7
```

Add `--github` to fetch live delivery statistics for your authored PRs with the signed-in
GitHub CLI. Only this option contacts GitHub. No model calls, scheduled uploads or public
runners are involved. Use `agent-report --disable` to detach the report hooks and erase
measurements. Read [measurement and privacy limits](docs/agent-report.md) before enabling.

### Optional worktree sweep

Agents leave a worktree behind for each branch, and a squash merge hides from Git that its
work has landed. `git-worktree-sweep` asks GitHub instead. It removes a worktree only when a pull
request was merged or closed at its exact commit, or it is detached at a commit on the default
branch. It keeps uncommitted changes, `.env` files, local databases and anything a running
process uses, and it never deletes a branch. Installing leaves the nightly run off. Run it from
a terminal outside any agent sandbox and read the dry run before enabling.

```sh
make install-sweep
~/.local/bin/git-worktree-sweep --dry-run
~/.local/bin/git-worktree-sweep --enable
```

It then sweeps `~/Code` at 03:00 and logs to `~/Library/Logs/git-worktree-sweep.log`. Lines marked
`review` are clean worktrees whose work isn't known to be on GitHub; decide those yourself. After
updating the checkout, run `make install-sweep` again. Use `--disable` to stop.

### Optional Docker sweep

Test containers leave unnamed volumes, images and build cache behind. `docker-sweep` removes unnamed
volumes that no container has, unused images over a week old and build cache not used for a week.
Containers and named volumes stay, and so does everything a stopped container still uses. Docker
decides an image's age, usually from when its name first appeared on the machine. Rebuilding under
the same name doesn't reset it, so push or run a local image you want to keep. It refuses a Docker
on another machine.

```sh
make install-docker-sweep
~/.local/bin/docker-sweep --dry-run
~/.local/bin/docker-sweep --enable
```

It then runs at 03:30 on the Docker that was in use when you enabled it, and logs to
`~/Library/Logs/docker-sweep.log`. Enable it again after switching Docker. After updating the checkout,
run `make install-docker-sweep` again. Use `--disable` to stop.

## Optional personal dotfiles

Return to the root of the dotfiles clone. To manage shell, SSH and Git settings too,
inspect `home/` first. This changes your configured source and asks for Git identity. Use a public
no-reply address for public commits. Keep personal packages in your own Brewfile
outside the clone. Existing apps are left installed.

```sh
chezmoi init --source "$PWD"
make diff
make apply
```

Use `~/.zshenv.local`, `~/.zshrc.local`, `~/.config/git/local` and `~/.ssh/config.d/` for local settings.
Optional configs for Ghostty, Starship, Atuin, lazygit and SwiftBar install no apps.

## Evaluate a change

Run `make eval` to test [offline scenarios](evals/README.md) with Python 3.9+.
The tests check how we grade outcomes, such as a skipped authorization decision
or lost work after a restart. They never run a model or read your sessions.

## Contributing

Run `make lint` with ShellCheck, shfmt and actionlint installed alongside the base
tools. `make check` also validates Ghostty and the skills with Claude Code. CI checks
privacy and secrets. Never commit login state, hook output or real machine settings.
