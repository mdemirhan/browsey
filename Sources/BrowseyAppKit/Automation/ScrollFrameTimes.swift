// How long the main thread takes over each frame while the folder's view or the Viewer's filmstrip scrolls, or a
// command repeats as a held key repeats it: the scenario's `scroll` and `hold` steps and the frame-time test
// (`FrameTimeGUITests`, run by scripts/frame-times.sh) measure the same way
#if DEBUG
    import AppKit

    /// The frame times of one scroll of the folder's view or the filmstrip, or of a held key, in milliseconds.
    struct ScrollFrameTimes: Equatable, Sendable {
        /// A frame at 120 Hz.
        static let frameMs = 1000.0 / 120

        var times: [Double]

        var count: Int { times.count }
        var medianMs: Double { times.isEmpty ? 0 : times.sorted()[times.count / 2] }
        var slowestMs: Double { times.max() ?? 0 }
        /// The frames that took longer than a frame.
        var lateCount: Int { times.filter { $0 > Self.frameMs }.count }
        /// The share of frames that took longer than a frame, 0 to 1.
        var lateShare: Double { times.isEmpty ? 0 : Double(lateCount) / Double(times.count) }

        /// The scroll view of the folder on screen in `window`: the Icons view's or the Compact List's, else the List's.
        @MainActor
        static func folderScrollView(in window: NSWindow) -> NSScrollView? {
            Views.first(NSCollectionView.self, in: window.contentView)?.enclosingScrollView
                ?? Views.folderTable(in: window)?.enclosingScrollView
        }

        /// The scroll view of the Viewer's filmstrip in `window`, while it shows.
        @MainActor
        static func filmstripScrollView(in window: NSWindow) -> NSScrollView? {
            guard
                let strip = Views.first(
                    FilmstripView.self, in: window.contentView, where: { !$0.isHiddenOrHasHiddenAncestor })
            else { return nil }
            return Views.first(NSScrollView.self, in: strip)
        }

        /// Scrolls the folder's view, or the Viewer's filmstrip (`filmstrip`), by `distance` points over
        /// `milliseconds`, a step each frame at 120 Hz (sideways in the Compact List and the strip), timing the main
        /// thread over each frame: the scroll, the layout of the items it brings in, their drawing and the commit. It
        /// moves the clip view itself, so it times the main thread's part of scrolling, which a trackpad's responsive
        /// scrolling would otherwise hide. It stops at the end of the folder or the strip: a scroll longer than it times only
        /// the frames that moved. Nil with no such view.
        @MainActor
        static func measure(
            by distance: Double, milliseconds: Int, window: NSWindow, filmstrip: Bool = false
        ) async -> ScrollFrameTimes? {
            guard let scrollView = filmstrip ? filmstripScrollView(in: window) : folderScrollView(in: window) else {
                return nil
            }
            let clip = scrollView.contentView
            let start = clip.bounds.origin
            let document = scrollView.documentView?.frame.size ?? .zero
            let maxX = max(0, document.width - clip.bounds.width)
            let maxY = max(0, document.height - clip.bounds.height)
            let sideways = filmstrip || (scrollView as? ItemGridScrollView)?.wheelScrollsSideways == true
            let count = max(1, Int(Double(milliseconds) / frameMs))
            var times: [Double] = []
            var last = start
            for step in 1...count {
                let along = distance * Double(step) / Double(count)
                let target =
                    sideways
                    ? NSPoint(x: min(maxX, max(0, start.x + along)), y: start.y)
                    : NSPoint(x: start.x, y: min(maxY, max(0, start.y + along)))
                // At the end of the folder or the strip the target stops moving: the frames after it would move nothing and only
                // lower the numbers.
                if target == last { break }
                last = target
                let began = ContinuousClock.now
                clip.scroll(to: target)
                scrollView.reflectScrolledClipView(clip)
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                CATransaction.flush()
                times.append(Double((ContinuousClock.now - began).milliseconds))
                try? await Task.sleep(for: .milliseconds(Int(frameMs)))
            }
            return ScrollFrameTimes(times: times)
        }

        /// What a `hold` timed: each frame, the gaps from one frame's start to the next's, how many steps ran, and whether
        /// it stopped before they all had run and an interval had passed after the last (its limit passed, a step no
        /// longer applied, or its task was cancelled).
        struct Held {
            var frames: ScrollFrameTimes
            var gaps: ScrollFrameTimes
            var stepped: Int
            var stopped: Bool
        }

        /// How long a `hold` goes on at most: a step's 30 s, less the 5 s the runner then waits for the window to
        /// settle, less a margin, so what it timed is always reported.
        static let holdLimit: Duration = .seconds(20)

        /// Runs `step` `count` times, one every `everyMilliseconds` and at most one a frame, as a key held down repeats it
        /// and the app takes each repeat in a pass of its own, and times the main thread over each frame at 120 Hz
        /// meanwhile, as a scroll's: a step's frame has the step, and the others what came in since (pictures read, the
        /// strip's previews). `gaps` are the times from one frame's start to the next's, a frame's own and its pause of a
        /// frame with them: one much longer had the main thread held by work outside the frames. It goes on until every
        /// step has run and an interval (`everyMilliseconds`, a frame at least) has passed since the last, so the last
        /// step's work is timed too, however late the steps fell; past `limit`, once a step no longer applies, or once
        /// its task is cancelled, it stops with what it timed. Nil where the first step couldn't be run.
        @MainActor
        static func hold(
            count: Int, everyMilliseconds: Int, window: NSWindow, limit: Duration = holdLimit, step: () -> Bool
        ) async -> Held? {
            let start = ContinuousClock.now
            let every = Double(everyMilliseconds)
            let after = Duration.microseconds(Int(max(every, frameMs) * 1000))
            var times: [Double] = []
            var gaps: [Double] = []
            var stepped = 0
            var lastStep: (ended: ContinuousClock.Instant, frame: Int)?
            var lastBegan: ContinuousClock.Instant?
            func held(stopped: Bool) -> Held {
                Held(
                    frames: ScrollFrameTimes(times: times), gaps: ScrollFrameTimes(times: gaps), stepped: stepped,
                    stopped: stopped)
            }
            while !Task.isCancelled {
                let began = ContinuousClock.now
                if stepped < count, Double(stepped) * every <= Double((began - start).milliseconds) {
                    guard step() else { return stepped == 0 ? nil : held(stopped: true) }
                    stepped += 1
                    // The interval after the last step runs from when it ended, however long it took.
                    lastStep = (.now, times.count)
                }
                // Each frame timed has its gap from the one before, so there is one gap fewer than frames.
                if let lastBegan { gaps.append(Double((began - lastBegan).milliseconds)) }
                lastBegan = began
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                CATransaction.flush()
                let now = ContinuousClock.now
                times.append(Double((now - began).milliseconds))
                // Ended once the interval has passed since the last step and a frame after its own was timed.
                if stepped == count, let lastStep, now - lastStep.ended >= after, times.count > lastStep.frame + 1 {
                    return held(stopped: false)
                }
                if now - start >= limit { return held(stopped: true) }
                do {
                    try await Task.sleep(for: .microseconds(Int(frameMs * 1000)))
                } catch {
                    return held(stopped: true)
                }
            }
            return held(stopped: true)
        }
    }
#endif
