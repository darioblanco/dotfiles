---
name: empirical-research
description: Test an idea, request or claim against the project's principles and goals and with evidence before building it. Use when asked whether something is worth doing, which option is better, whether a tool or approach would help, or to evaluate a new idea, article or proposal.
---

# Empirical research

The goal is a recommendation someone can check: yes, no or not yet, with the evidence behind
it. A well-supported no is a good result.

## 1. Frame

- Read `docs/principles.md` and `docs/goals.md`, or whatever the repository uses instead,
  with its AGENTS.md and the decision records for the area. If there are none, say so and ask
  for the goal only if the answer depends on it. Never invent principles, metrics or targets.
- Restate the idea as a claim that could turn out false: "X improves Y by at least Z for W".
  Name the goal Y belongs to. If it serves no goal, report that first.
- Check whether it was already decided or tried. A new argument can reopen a decision. The
  same argument again can't.
- Name every principle it touches. A conflict with one is a finding for the owner, never
  something to argue away.

## 2. Decide what would change your mind

Before looking at results, write down the measure, the baseline, the result that means yes and
the result that means no. Set a time or cost limit. If no result could change the
recommendation, skip the experiment and say why.

## 3. Get evidence

Use the cheapest source that can settle the claim, in this order:

1. What exists: code, history, metrics, incidents, earlier experiments.
2. Primary sources: documentation, source code, papers. An article or a vendor's own number is
   a claim to test.
3. The smallest experiment: a benchmark, a prototype, a replay on synthetic or permitted data.

- Compare with the baseline and with doing nothing. Change one thing at a time.
- Repeat noisy measurements and report the spread. Say how large the sample is.
- Look for the case that breaks the idea as hard as for the one that supports it.
- Keep experiments local and disposable, and remove what they created. Production, customer
  data, spending and new dependencies need the owner's approval.

## 4. Recommend

Keep it to a page, the answer first:

- **Recommendation:** yes, no or not yet, and how confident you are.
- **Evidence:** what was measured against the thresholds from step 2, with commands or links to
  repeat it. Separate what you measured, what you read and what you assume.
- **Principles and goals:** which it serves, which it strains.
- **Cost and exit:** what it takes to build and keep, and how to undo it.
- **Unknown:** what wasn't tested and what would change the answer.

If the thresholds turned out wrong, say so and show both. Never move them quietly.

## Who decides

Make reversible choices within the approved scope yourself: record the recommendation and carry
it out. Anything else is the owner's decision, unless they have explicitly delegated that kind.
Unattended, defer it and continue independent work.

For the owner's decisions, commit to your recommendation before you know their choice, then
record both where the project keeps decisions. That record shows how often they agree and where
they don't. When an answer exposes a missing or wrong principle, propose the edit instead of
working around it.
