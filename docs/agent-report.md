# Reading a weekly agent report

Start with `agent-report --days 7`. Compare similar workloads and inspect which operations
generate the most requests before changing any permission. Check a few real examples locally.
A short synthetic regression case can then capture the failure without revealing the work.

## What the counters mean

- A session is a distinct session identifier seen during the window. Starts include resumes.
  The span measures the first to last observed event in the window. It includes idle time
  and excludes sessions without two different timestamps from the median. A stop can end a
  turn while the session continues.
- Permission requests include automatic decisions. A delayed Claude notification is a separate
  signal and can overlap a request. Missing hook support, untrusted hooks, oversized inputs
  and client errors can leave gaps. Compare the rates within each client. Neither the number
  of human interruptions nor autonomous goal completion can be inferred from these counts.
- A failure followed by a success for the identical shell command in the same session and
  working directory within one hour counts once, against its most recent failed attempt.
  This misses changed commands and cannot tell who fixed the problem. A tool without an
  observable outcome is counted separately. Shell categories are approximate.
- The guidance fingerprint covers shared instructions, the goal skill and, for Claude, the
  sandbox instructions on disk. A running session can still have an older version loaded.
  The fingerprint excludes logins, models, project instructions and private grants.

## Optional delivery view

`agent-report --github` adds a separate snapshot of PRs you opened in the selected window,
across the repositories visible to your GitHub CLI account. It reads up to 500 PRs within one
minute. Truncated results cover only the returned sample. PR identifiers stay in memory for
deduplication. No local activity data goes into the query.

The first formal review ignores comments. Dismissed, missing, tied or incomplete first decisions
are unknown. Change requests count submitted reviews, including multiple reviews on a PR.
The median covers merged PRs only. Latest-commit Actions results omit non-Actions checks.
A green rerun leaves the original attempt unknown. Incomplete review or suite lists (over 50
formal reviews or 30 suites per PR) are excluded from those metrics. A green final commit
can follow a failed earlier revision. A merge alone provides no evidence of deployment.
The production metric requires a successful GitHub deployment status on the exact merge
commit, at or after merge, for an environment named `production`. It measures PR creation
to the earliest such status. Missing permissions, other environment names, deployments
of subsequent commits and incomplete histories (more than three deployments or five statuses
each) can leave this unknown. No production service is queried. Keep delivery aggregates
separate from agent performance unless you have reliable attribution.

## Storage and removal

The optional source under `report/` is separate from the default chezmoi source. Only run
`make install-report` after reviewing the code. Repeat it explicitly to update. The observer
reads hook input in memory under a network-denied macOS sandbox, emits no permission response
and discards raw fields. It stores timestamps, client, guidance fingerprint, event and category
in a private SQLite database under `~/.local/state/agent-report`. A random local key transforms
session IDs, working directories and eligible shell commands into opaque equality tokens.
These are pseudonymous. Anyone with the key and database could test guessed values. Keep
the entire directory private. No transcript, prompt, source text or command line is stored.

The window is 1–28 days. Events older than 28 days expire during collection, on reporting
or at the next daily cleanup while logged in. Use `agent-report --disable` before removing
the executable or Python files. It removes only matching report hooks and the cleanup job
and erases the key and database. Backups and client-owned histories have separate lifetimes.
Normal dotfile installs do not enable, update or uninstall this optional component.
