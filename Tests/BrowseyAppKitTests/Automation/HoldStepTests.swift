// The scenario's `hold` step: a command run as a held key repeats it, every frame timed meanwhile
#if DEBUG
    import AppKit
    import Foundation
    import Testing

    @testable import BrowseyAppKit

    @MainActor
    @Suite struct HoldStepTests {
        /// A limit no run reaches: in a full run the main actor is shared by every test, and each frame's pause can wait
        /// long for it, so the tests that need every step to run don't race the clock.
        private static let noLimit: Duration = .seconds(3600)

        /// A window never put on screen: its frames are laid out and drawn all the same.
        private func window() -> NSWindow {
            NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless], backing: .buffered,
                defer: true)
        }

        // Every step runs, one at a time, and the hold goes on an interval past the last, so its work is timed.
        @Test func everyStepRunsAndTheLastIsTimed() async throws {
            var calls = 0
            var lastCall = ContinuousClock.now
            let held = try #require(
                await ScrollFrameTimes.hold(count: 5, everyMilliseconds: 10, window: window(), limit: Self.noLimit) {
                    calls += 1
                    lastCall = .now
                    return true
                })
            let ended = ContinuousClock.now
            #expect(calls == 5)
            #expect(held.stepped == 5)
            #expect(!held.stopped)
            #expect(ended - lastCall >= .milliseconds(10))
            #expect(held.frames.count >= 5)
            #expect(held.gaps.count == held.frames.count - 1)
        }

        // Steps slower than their interval fall behind it: each still runs alone in its frame, and an interval passes
        // after the last.
        @Test func stepsThatFallBehindStillRunEachAndTheLastIsTimed() async throws {
            var calls = 0
            var lastCall = ContinuousClock.now
            let held = try #require(
                await ScrollFrameTimes.hold(count: 4, everyMilliseconds: 2, window: window(), limit: Self.noLimit) {
                    calls += 1
                    Thread.sleep(forTimeInterval: 0.02)
                    lastCall = .now
                    return true
                })
            let ended = ContinuousClock.now
            #expect(calls == 4)
            #expect(held.stepped == 4)
            #expect(!held.stopped)
            #expect(held.frames.count >= 4, "one step a frame")
            #expect(ended - lastCall >= .microseconds(Int(ScrollFrameTimes.frameMs * 1000)))
        }

        // Past its limit it stops with what it timed, saying how many steps ran.
        @Test func itStopsAtItsLimitWithWhatItTimed() async throws {
            var calls = 0
            let held = try #require(
                await ScrollFrameTimes.hold(
                    count: 1000, everyMilliseconds: 10, window: window(), limit: .milliseconds(150)
                ) {
                    calls += 1
                    return true
                })
            #expect(held.stopped)
            #expect(held.stepped == calls)
            #expect(calls > 0 && calls < 1000)
            #expect(!held.frames.times.isEmpty)
        }

        // A command that no longer applies stops it with the steps that ran; one that never applied gives nothing.
        @Test func aStepThatNoLongerAppliesStopsIt() async throws {
            var calls = 0
            let held = try #require(
                await ScrollFrameTimes.hold(
                    count: 10, everyMilliseconds: 5, window: window(), limit: Self.noLimit
                ) {
                    calls += 1
                    return calls < 3
                })
            #expect(held.stepped == 2)
            #expect(held.stopped)
            #expect(held.gaps.count == held.frames.count - 1)
            let never = await ScrollFrameTimes.hold(
                count: 10, everyMilliseconds: 5, window: window(), limit: Self.noLimit
            ) { false }
            #expect(never == nil)
        }

        // Cancelled, it stops at once with what it timed, running no further step.
        @Test func cancelledItStops() async throws {
            var calls = 0
            let window = window()
            let task = Task { @MainActor in
                await ScrollFrameTimes.hold(count: 1000, everyMilliseconds: 10, window: window, limit: Self.noLimit) {
                    calls += 1
                    return true
                }
            }
            // Cancelled once it is under way: the hold shares the main actor with this test, so it waits in its pause.
            // Waited for by the wait's own turns: in a full run the main actor is the bundle's, and a minute of other
            // tests' layouts there once ran out a wait by the wall clock before the hold had stepped twice
            // (`docs/process/debugging.md`).
            #expect(await waitUntil { calls >= 2 })
            task.cancel()
            let atCancel = calls
            let held = try #require(await task.value)
            #expect(held.stopped)
            #expect(held.stepped == atCancel, "no step after the cancel")
            #expect(calls == atCancel)
            #expect(atCancel >= 2 && atCancel < 1000)
            #expect(!held.frames.times.isEmpty)
            #expect(held.gaps.count == held.frames.count - 1)
        }

        // A hold whose steps would take longer than its limit is refused when the scenario is read.
        @Test func aHoldLongerThanItsLimitIsRefused() throws {
            #expect(throws: Scenario.ParseError.self) {
                try Scenario.parse(
                    Data(
                        #"{"name": "x", "steps": [{"step": "hold", "command": "nextViewerFile", "count": 1000, "everyMs": 20}]}"#
                            .utf8))
            }
            #expect(throws: Never.self) {
                try Scenario.parse(
                    Data(
                        #"{"name": "x", "steps": [{"step": "hold", "command": "nextViewerFile", "count": 600, "everyMs": 33}]}"#
                            .utf8))
            }
        }
    }
#endif
