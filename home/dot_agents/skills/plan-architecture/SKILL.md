---
name: plan-architecture
description: Write a design plan before building something non-trivial. Use for new features, new services or modules, changes that cross a module boundary or add a public interface, data model or API changes, and whenever someone asks to plan, design or architect something.
---

# Architecture plan

The goal is to make the important decisions explicit and cheap to change before any code
exists. Ask for approval only for material decisions outside the approved scope.
For reversible implementation work, record the approach and proceed. When unattended,
defer decisions that require approval and continue independent work.

## Before writing

- Read the relevant code, the repository's AGENTS.md and docs, and similar existing features.
  Follow the established patterns unless there is a reason not to, and say what it is.
- If the repository has `docs/principles.md` or `docs/goals.md`, read them. Name the goal the
  design serves and any principle it strains. Use `empirical-research` when the choice depends
  on a claim nobody has tested.
- If the request is ambiguous, group only the questions that materially change the design.

## The plan

Keep it to a page. Write it in the conversation, or in `docs/plans/<topic>.md` if the
repository keeps plans.

1. **Goal and non-goals.** What changes for the user or system, and what is explicitly out of
   scope.
2. **Approach.** The design in a few sentences. If there were real alternatives, name them and
   why this one wins (simplicity, reversibility, fit with the codebase).
3. **Boundaries.** Which modules, services or packages change; new public interfaces (functions,
   endpoints, events, schemas) with their shapes; who owns what. Dependencies point one way,
   with no cycles. HTTP APIs follow [Google's AIPs](https://google.aip.dev/): resources and
   standard methods, cursor pagination, idempotency keys on writes that clients retry, errors
   as RFC 9457 problem details, and only additive changes without a new version.
4. **Data flow.** How data enters, moves and is stored, including migrations and
   backwards compatibility for stored data and APIs.
5. **Failure modes.** What can fail (dependencies down, bad input, partial writes, retries,
   concurrency), how each is handled, and how it becomes visible (errors, logs, metrics).
   Remote calls have timeouts and cancellation, and queues have a bound and a policy for when
   they are full.
6. **Performance.** Only for hot paths: the expected load, the data structures chosen for its
   access pattern, and the benchmark on realistic data that will show it holds. Measure before
   optimising.
7. **Security and privacy.** Authentication, authorisation, secrets, personal or sensitive data,
   and what gets logged.
8. **Test strategy.** Which behaviours get unit, integration or end-to-end tests, what runs
   locally (containers, emulators, fakes), and how coverage stays at the required threshold.
9. **Steps.** Small, independently testable increments in order, each ending green.
   For a multi-step goal, use a table with ID, prerequisites, scope, acceptance check and state.
   Include a check for the combined outcome, a stopping condition and any publication limits.
   Use the private session plan for checkpoints unless the repository provides a plan file.
10. **Risks and open questions.**

## After approval

Run ready tasks within the approved scope. Test each result and record its input revisions.
If a decision changes the scope, pause the affected tasks and continue independent work.
