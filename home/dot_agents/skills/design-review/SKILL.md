---
name: design-review
description: Review how rendered screens look and work against the project's own design rules, or check several apps for design consistency. Use after changing a user interface, before shipping a screen, when asked whether a design is good or consistent, or to find where apps have drifted apart.
---

# Design review

The goal is a short list of problems a person can check on a picture, each tied to a rule or to
a task someone can't finish. Review what is rendered. Reading the code alone is not a design review.

## 1. Frame

- Read the project's design guide (`design.md` or equivalent), the guide of the app concerned,
  its product page or `docs/principles.md`, and any decision record on design. If there is no
  guide, say so and compare with the closest finished screen. Never invent a rule.
- State the setting (a phone, a desk, a public screen, a visitor's page) and the task: who is
  here, what they came to do and how they know it worked.
- Pick the reference: the closest existing screen for the same task in the same setting.

## 2. Look

- Render the screens from the component catalogue, or from the app run locally with synthetic
  data. Wait for fonts and images. A screen that didn't load is untested, not passed.
- Cover the usual state, empty, loading, error, read-only, the longest text in the longest
  language, and the smallest and largest sizes the guide names.
- Put the screen beside its reference. Look at the pictures, not only the measurements.
- Measure what the eye misjudges: type, control height, radius, spacing, contrast and overflow.
- Check the keyboard order, visible focus, names for screen readers and reduced motion.

## 3. Judge

- Give the pictures and the task, without your opinion, to a fresh reviewer when one is
  available. Ask what the screen is for, what they would do next and what is unclear.
- Before calling a difference a defect, look for the reason in the guides and decision records,
  and check that the code you compared is current. A documented exception is not a defect. An
  exception that several apps share belongs in the shared guide.
- Sort each finding:
  - **Blocks the task:** someone can't finish, misreads a result or can't perceive the screen.
  - **Breaks a rule:** name the rule and where it is written.
  - **Drift:** the same task in the same setting looks different and nobody wrote down why.
  - **Taste:** no rule or task is affected. Keep it apart, for the owner or designer to decide.

## Consistency across apps

Group screens by setting and task, never by app, and compare within a group: signing in, a list,
one record, a form, settings, an empty page, a failure. Compare the words too: one name for each
thing, one way to say an action, one date format. Then find the cause, usually a copied
component, a rule that makes changing the shared one costly, or a guide describing only one app.
Fix the cause once and propose a check that would catch it next time.

## 4. Report

Lead with whether it is ready, or what makes the apps look apart. For each finding give the
screen and state, the picture, the rule or task, and the smallest fix, most serious first. List
the states and sizes you didn't see.

Fix clear rule breaks within the approved scope and picture them again. Changing a rule, a shared
component or agreed wording is the owner's or designer's decision.
