---
name: run-goal
description: Execute or resume a multi-step goal with dependencies, parallel work, independent verification and a clear stopping point.
---

# Run a goal

Start from the requested result. Record the acceptance command or observation, the time
or retry budget, the permitted actions and the publication limit. Keep a single private
checkpoint in the session plan or a local file outside version control. Give the user
its location on handoff. Never include secrets or transcripts. Keep a never list of paths
and approaches that are off limits.

| ID | Needs | Scope and owner | Inputs | Check | State | Output revision | Dead ends | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| A | none | reproduce problem | base revision | regression fails as expected | ready | pending | unit test: expected fail, got pass | run test |
| B | none | record baseline | base revision | existing tests pass | ready | pending | none | save summary |
| C | A, B | implement change | A and B revisions | regression passes | pending | pending | none | integrate |
| D | C | independent verification | C revision | full suite and review | pending | pending | none | report |

1. Check for duplicate or missing IDs and cycles. Keep a dependency only if the task breaks
   when started before its input finishes. Drop habitual ones. Use the simplest valid order.
   Run steps that must give the same output for the same input (merge, sort, dedupe, count)
   as code, not agent calls.
2. Start ready work. Parallelize only independent tasks within the allowed budget.
   Use separate worktrees for writers. Give each worker its scope, inputs and check.
   One coordinator owns shared files, the checkpoint and any authorized publication.
3. Run each check. Record the command, outcome and exact revision or diff fingerprint.
   Freeze passed work. On failure, record the attempt, expected and actual result as a dead
   end, isolate the cause and rerun only that task with its feedback. Continue unrelated
   work. Stop and escalate when the budget runs out or the same actual result returns twice.
4. On resume, read dead ends and the never list before any retry. Compare the actual
   branch, diff and dependency revisions with the checkpoint. Reopen changed tasks and
   their dependents. Never reuse approvals for a different commit.
5. Verify the integrated result. Report evidence, remaining risks and decisions together.

In Rex, use the installed Rex skill or run `rex skill show`. Keep one session per goal
and use named tabs for independent work. Preserve focus and wait for finite checks.
Respect sandbox boundaries. Never use another terminal to escape a denied action.
