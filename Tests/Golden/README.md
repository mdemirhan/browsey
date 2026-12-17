# Goldens

`Tests/Golden/*.json` are expected results kept by hand.
Read this before changing one.

- **A golden's expected outputs are edited by hand, never regenerated from the code's own output**, as a regenerated golden tests nothing.
- **Whoever makes a change updates the goldens it moves, without asking the owner.**
  Each new value is checked against what the change should do, and one that doesn't follow from it is a bug to look into.
- **A golden is deleted only with the owner's yes.**
- **The tests of the golden helpers and the goldens' shapes run in every run**, not only in a release's: they take milliseconds, and a slip in a helper would make every golden test pass for the wrong reason.
- **Six are written as bases and each case's changes to its base** (shortcuts, command availability, preferences, the toolbar, right-click menus, Help; `Tests/BrowseyTestSupport/GoldenChanges.swift` says how), so what every case shares changes in one place.
  They are edited by hand in the bases and in the cases that differ.
  What a new command adds to them is in [docs/process/commands.md](../../docs/process/commands.md), "Goldens".
- **One exception:** a new input field whose value follows from a case's other inputs may be added to every case by script, as `listShowsItems` was.
- **A golden file holds its bases and cases only**, with no metadata fields, and keeps a value on one line where it fits in 120 columns, the width the code keeps to, else one entry a line.
- **At most ten of a golden's cases are generated ones, named "random …"**: their outputs can't be worked out by hand.
  Where a sweep of generated inputs is worth keeping, it is a seeded test of the rules the outputs must follow (`SeededGenerator` in `Tests/BrowseyTestSupport`), as for a folder's listing, shortcuts, saved preferences and nested paths.
