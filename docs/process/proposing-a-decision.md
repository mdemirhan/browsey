# Proposing an entry for decisions.md

Read when proposing an entry: how to write one, and what is not one.
The test and the six kinds of decision are in [decisions.md](../decisions.md), "What is a decision".

Write it so:

- **The promise, not the mechanism.**
  "A Replace never leaves the person with neither item", not how the code stages it.
  If an entry names how something is done, write what it guarantees instead;
  the how goes in a code comment or `behavior/`.
- **Its reach, not its layer.**
  A choice inside the code is a decision when reversing it would change much of the app;
  one that changes a single place (a cache size, a thread count, which API is used) is implementation: a code comment, or `records/`.
- **The general rule, not the instance.**
  If it is true of one feature only, it is behavior.
  Look for the rule behind it ("nothing moves rows under the pointer by itself", not "the tree's options are off at first").
- **One to three lines: the rule and why.**
  No sizes, timings, counts, measurements, type names or file names, unless the number is the rule itself (the minimum macOS).
  A changed entry says in a clause what it replaced and why.

None of these is a decision, even when the owner said it:

- **Go-aheads**: approving a mock, a layout or a proposal ("two columns is fine", "yes, do it").
- **One feature's specifics**: its look, wording, placement or default.
- **Per-setting scope**: whether one setting is the pane's or the app's.
  The owner is still asked each time ([principles.md](../principles.md));
  the answer goes in `behavior/`.
- **Numbers**: a limit, a size, a timing.
- **Results of work**: a fix confirmed, a measurement, an optimization left ([state/tech-debt.md](../state/tech-debt.md)), a fault left ([state/known-issues.md](../state/known-issues.md)).
- **The state of the app**: a feature not built yet, or built and taken out.
  "Not yet" is not a rule, and doing it later needs no decision reversed.
- **One feature's rule widened by an agent**: until the owner says yes to the wider rule, the feature's behavior stays in `behavior/`.

Three questions before proposing an entry: would it still be true after a redesign of the screens;
would someone reasonably do otherwise;
does it reach beyond one place, or is it a trade-off someone would otherwise "fix"?
A no to any of them, or doubt, and it isn't a decision.

**Nothing is added to, changed in or removed from this file without the owner's yes to its exact words.**
Propose the entry, with which kind of decision it is and why it passes, at the end of the piece of work, with the other open questions.
Without that yes, what was built goes in `behavior/`, and the proposal is listed in the report.
