# Browsey — Agent Instructions

Read `CLAUDE.md` first and follow all repository rules, test locks, commit conventions, and guidelines in `docs/principles.md`, `docs/decisions.md`, and `docs/process/code.md`.

## Engineering discipline for changes

1. **Keep fixes minimal.** Solve the bug with the smallest safe change inside the existing design. Do not introduce new state, abstractions, or parallel mechanisms when a small local edit fixes the issue — extra surface area creates new edge cases and lifecycle bugs.
2. **Verify platform and helper behavior before relying on it.** Never assume subtle macOS, AppKit, POSIX, or internal helper semantics (such as path canonicalization, appearance lookup, or error codes). Read the helper's full implementation and run a quick probe when OS behavior matters.
3. **Trace every caller, sibling path, and async boundary in one pass.** Before editing a helper, state transition, or async flow, check every call site, sibling branch (e.g., file vs. folder, sync vs. async, create vs. existing), lifecycle hook, and suspension point (`await`) that touches the same invariant, and verify boundary inputs before moving on.
