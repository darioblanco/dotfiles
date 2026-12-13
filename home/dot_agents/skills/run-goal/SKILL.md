---
name: run-goal
description: Execute or resume a multi-step goal with dependencies, parallel work, independent verification and a clear stopping point.
---

# Run a goal

Start from the requested result. Record the acceptance command or observation, the time
or retry budget, the permitted actions and the publication limit. Keep a single private
checkpoint in the session plan or a local file outside version control. Give the user
its location on handoff. Never include secrets or transcripts.

| ID | Needs | Scope and owner | Inputs | Check | State | Output revision | Next |
| --- | --- | --- | --- | --- | --- | --- | --- |
| A | none | reproduce problem | base revision | regression fails as expected | ready | pending | run test |
| B | none | record baseline | base revision | existing tests pass | ready | pending | save summary |
| C | A, B | implement change | A and B revisions | regression passes | pending | pending | integrate |
| D | C | independent verification | C revision | full suite and review | pending | pending | report |

1. Check for duplicate or missing IDs and cycles. Use the simplest valid order.
2. Start ready work. Parallelize only independent tasks within the allowed budget.
   Use separate worktrees for writers. Give each worker its scope, inputs and check.
   One coordinator owns shared files, the checkpoint and any authorized publication.
3. Run each check. Record the command, outcome and exact revision or diff fingerprint.
   On failure, isolate the cause. Continue unrelated work. Stop retrying when the budget
   runs out or two attempts produce no new evidence.
4. On resume, compare the actual branch, diff and dependency revisions with the checkpoint.
   Reopen changed tasks and their dependents. Never reuse approvals for a different commit.
5. Verify the integrated result. Report evidence, remaining risks and decisions together.

In Rex, use the installed Rex skill or run `rex skill show`. Keep one session per goal
and use named tabs for independent work. Preserve focus and wait for finite checks.
Respect sandbox boundaries. Never use another terminal to escape a denied action.
