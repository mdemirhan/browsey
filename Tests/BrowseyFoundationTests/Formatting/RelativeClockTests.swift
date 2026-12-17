import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFoundation

@MainActor
struct RelativeClockTests {
    private let zone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt

    private func local(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(
            from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute, second: second))
            ?? .distantPast
    }

    private final class Counter {
        var calls = 0
    }

    private final class Visibility {
        var visible = true
    }

    private func makeRig() -> (timers: TestTimers, clock: RelativeClock, visibility: Visibility) {
        // Thursday, 14:44:20.
        let timers = TestTimers(date: local(1, 14, 44, 20))
        let visibility = Visibility()
        let clock = RelativeClock(
            clock: { timers.date }, timeZone: zone, scheduler: timers,
            isWindowVisible: { visibility.visible })
        return (timers, clock, visibility)
    }

    @Test func readsTheMinuteThatIsNow() {
        let rig = makeRig()
        #expect(rig.clock.relativeNow == local(1, 14, 44, 0))
    }

    @Test func runsNoMinuteTimerForDatesThatDoNotReadInMinutes() {
        let rig = makeRig()
        let counter = Counter()
        let unsubscribe = rig.clock.subscribe { counter.calls += 1 }

        rig.timers.advance(3 * 3600)

        #expect(counter.calls == 0)
        unsubscribe()
        #expect(rig.timers.pending == 0)
    }

    @Test func ticksOnTheMinuteWhileADateOnScreenReadsInMinutes() {
        let rig = makeRig()
        let counter = Counter()
        let unsubscribe = rig.clock.subscribe { counter.calls += 1 }
        let release = rig.clock.holdMinuteTicks()

        rig.timers.advance(39)
        #expect(counter.calls == 0)
        rig.timers.advance(2)
        #expect(counter.calls == 1)
        #expect(rig.clock.relativeNow == local(1, 14, 45, 0))
        rig.timers.advance(60)
        #expect(counter.calls == 2)

        release()
        rig.timers.advance(10 * 60)
        #expect(counter.calls == 2)
        unsubscribe()
        #expect(rig.timers.pending == 0)
    }

    @Test func stopsTickingWhileTheWindowCanNotBeSeenAndCatchesUpWhenItCan() {
        let rig = makeRig()
        let counter = Counter()
        let unsubscribe = rig.clock.subscribe { counter.calls += 1 }
        let release = rig.clock.holdMinuteTicks()

        rig.visibility.visible = false
        rig.clock.windowStateDidChange()
        counter.calls = 0
        rig.timers.advance(10 * 60)
        #expect(counter.calls == 0)

        rig.visibility.visible = true
        rig.clock.windowStateDidChange()
        #expect(counter.calls == 1)
        rig.timers.advance(60)
        #expect(counter.calls == 2)

        release()
        unsubscribe()
    }

    @Test func ticksAtMidnightWhenTodayBecomesYesterday() {
        let rig = makeRig()
        let counter = Counter()
        let unsubscribe = rig.clock.subscribe { counter.calls += 1 }

        rig.timers.advance(9 * 3600 + 15 * 60)
        #expect(counter.calls == 0)
        rig.timers.advance(60)
        #expect(counter.calls == 1)
        // And again the night after.
        rig.timers.advance(24 * 3600)
        #expect(counter.calls == 2)

        unsubscribe()
        #expect(rig.timers.pending == 0)
    }

    @Test func releasingTwiceDoesNothingTheSecondTime() {
        let rig = makeRig()
        let counter = Counter()
        let first = rig.clock.holdMinuteTicks()
        let second = rig.clock.holdMinuteTicks()
        let unsubscribe = rig.clock.subscribe { counter.calls += 1 }
        first()
        first()
        rig.timers.advance(61)
        // The second hold is still there.
        #expect(counter.calls == 1)
        second()
        unsubscribe()
    }
}
