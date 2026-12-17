// The clock a window's parts set their timers on
import BrowseyFoundation
import Foundation

/// The window's clock, which each of its parts holds: every timer set, sleep and look at the time asks the window's
/// services for the clock then (`ExplorerServices.timers`), never when the part was made. So a clock put in the
/// services, as a test puts its own, reaches every part, those made before it too.
@MainActor
final class WindowClock: TimerScheduling {
    private let clock: () -> any TimerScheduling

    init(_ clock: @escaping () -> any TimerScheduling) {
        self.clock = clock
    }

    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> TimerToken {
        clock().schedule(after: delay, action)
    }

    func sleep(for delay: Duration) async -> Bool {
        await clock().sleep(for: delay)
    }

    var now: ContinuousClock.Instant { clock().now }
}
