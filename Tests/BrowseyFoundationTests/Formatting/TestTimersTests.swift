// The test clock fires what falls due in order, ends a rest set again for what is left, and never moves back
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@MainActor
struct TestTimersTests {
    // A rest measured against the clock and set again for what is left, as Previews waits out a scroll, ends once it
    // is over, whatever time it starts at: seconds summed in a `Double` left a sliver at some, set again forever.
    @Test func aRestSetAgainForWhatIsLeftEnds() {
        for tenth in 0..<50 {
            let timers = TestTimers()
            timers.advance(Double(tenth) / 10)
            let began = timers.now
            var sets = 0
            var ended = false
            func waitOutTheRest() {
                sets += 1
                guard sets < 10 else { return }
                let left = 0.2 - (timers.now - began) / .seconds(1)
                _ = timers.schedule(after: max(0, left)) {
                    if timers.now - began < .delay(0.2) { waitOutTheRest() } else { ended = true }
                }
            }
            waitOutTheRest()
            timers.advance(0.2)
            #expect(ended && sets == 1, "from \(Double(tenth) / 10) s")
        }
    }

    @Test func timersDueAtOnceFireInTheOrderSet() {
        let timers = TestTimers()
        var fired: [Int] = []
        for number in 0..<5 { _ = timers.schedule(after: 1) { fired.append(number) } }
        _ = timers.schedule(after: 0.5) { fired.append(-1) }
        timers.advance(1)
        #expect(fired == [-1, 0, 1, 2, 3, 4])
        #expect(timers.pending == 0)
    }

    // A timer's action that moves time on itself leaves it there: the advance it fired in doesn't take it back.
    @Test func anAdvanceInsideATimerLeavesTimeWhereItWent() {
        let timers = TestTimers()
        _ = timers.schedule(after: 0.1) { timers.advance(1) }
        timers.advance(0.5)
        #expect(abs(timers.time - 1.1) < 1e-9)
    }

    @Test func aTokenCancelledOnAnotherThreadDoesNotFire() async {
        let timers = TestTimers()
        var fired = false
        let token = timers.schedule(after: 1) { fired = true }
        await Task.detached { token.cancel() }.value
        timers.advance(2)
        #expect(!fired)
        #expect(timers.pending == 0)
    }
}
