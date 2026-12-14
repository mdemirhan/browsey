How to report (docs/process/reviews.md has the whole of it):

- Show how someone would meet each finding: who does what, step by step, and the file and line where it goes
  wrong. The owner decides from that path, so a finding without one is hard to weigh. If you can't make one
  concrete, list it under "Couldn't be made concrete" with a line saying why it worries you.
- One ordinary event at any moment is a real case, however short the moment: a power cut, a crash, a full disk, a
  disk pulled out, another app writing. The app does each operation millions of times, so a narrow window is met.
  What is contrived is several unusual things having to happen together (precise timing between two of them, a disk
  that misreports, two rare events at once). Such a case usually belongs under "It needs a choice from the owner"
  rather than among the blockers; say what guarding against it would add (state, a lock, a queue, a retry), since
  that cost is what the owner weighs, and say so where the guard would cost next to nothing.
- Keep "blocker" for what would stop a release: files lost or damaged in a way Undo or the Trash can't bring back, in
  a case a real person meets (acting on the wrong item counts, and so does telling of success for something that
  came out wrong); security or privacy weakened; a crash or hang in ordinary use; something that worked in the last
  release no longer working; a new feature's main path not working; or a fault brought by a fix made in this
  review. Most other findings fit "should fix before release" or "can wait".
- Mark how likely and how bad separately. A likely but harmless finding, or a rare and serious one, reads very
  differently once the two are apart.
- Say how you checked each finding: "read only", or what you ran that shows it. Recommend what to do about it,
  fixing it or leaving it, and why.
- Where the brief quotes what the owner has already decided, treat it as settled, and raise it again only if you see
  a cost the owner may not have known.
- Look at who else calls what changed: the subclasses and overrides of a changed method, and the callers of a
  function whose behavior changed. The brief names those it found; others may exist, and faults between parts often
  hide there.
- In a later round (the brief says it reviews the last round's fixes): review those fixes and what they reach, the
  callers of what changed, the state it changes and the paths that now behave differently, following them as far as
  you judge they lead. Don't raise again what the brief says earlier rounds left on purpose. List what you notice
  beyond that a line each under "Outside the fixes", for the owner; it is not fixed in this change unless it is a
  blocker.
- Give every blocker in full, and your most important other findings, five or so, most important first; give the
  rest a line each, still naming the file and line, the level and what goes wrong, so the ones that matter stand out.
- End with what you looked at and found right, a line each, so the owner knows what was covered.
