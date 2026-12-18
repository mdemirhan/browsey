import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyFileSystem

private let deprecated = "hdiutil: WARNING: 'hdiutil attach ...' is deprecated.\n"

private func plist(_ body: String) -> String {
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\">\n<dict>\n\(body)\n</dict>\n</plist>\n"
}

/// What `hdiutil attach -plist` prints for an APFS image: the partition map and container without a mount
/// point, the volume with one.
private func attachOutput(_ mountPoints: String...) -> String {
    let volumes = mountPoints.map { mountPoint in
        """

        \t\t<dict>
        \t\t\t<key>dev-entry</key>
        \t\t\t<string>/dev/disk6s1</string>
        \t\t\t<key>mount-point</key>
        \t\t\t<string>\(mountPoint)</string>
        \t\t\t<key>potentially-mountable</key>
        \t\t\t<true/>
        \t\t\t<key>volume-kind</key>
        \t\t\t<string>apfs</string>
        \t\t</dict>
        """
    }.joined()
    return plist(
        """
        \t<key>system-entities</key>
        \t<array>
        \t\t<dict>
        \t\t\t<key>content-hint</key>
        \t\t\t<string>GUID_partition_scheme</string>
        \t\t\t<key>dev-entry</key>
        \t\t\t<string>/dev/disk5</string>
        \t\t\t<key>potentially-mountable</key>
        \t\t\t<false/>
        \t\t</dict>\(volumes)
        \t</array>
        """)
}

private func ok(_ stdout: String) -> HdiutilResult { HdiutilResult(ok: true, stdout: stdout, stderr: deprecated) }
private func failed(_ stderr: String) -> HdiutilResult {
    HdiutilResult(ok: false, stdout: "", stderr: deprecated + stderr)
}

/// A flag the attach waits on, to hold a mount half done.
private actor Gate {
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var isWaiting = false

    func wait() async {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            isWaiting = true
        }
    }

    func open() {
        continuation?.resume()
        continuation = nil
    }
}

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [[String]] = []
    private var handedOff: [String] = []
    private var mounted = 0
    private var attaches = 0

    func call(_ args: [String]) { lock.withLock { recorded.append(args) } }
    func handOff(_ path: String) { lock.withLock { handedOff.append(path) } }
    func didMount() { lock.withLock { mounted += 1 } }
    func attachCount() -> Int {
        lock.withLock {
            attaches += 1
            return attaches
        }
    }

    var calls: [[String]] { lock.withLock { recorded } }
    var firstWords: [String] { calls.compactMap(\.first) }
    var handOffs: [String] { lock.withLock { handedOff } }
    var mountedCount: Int { lock.withLock { mounted } }
}

/// What the opener told the Activity list, in order.
private final class OpeningEvents: @unchecked Sendable {
    struct Event: Equatable {
        var path: String
        var ended: DiskImageOpenResponse.Status?
    }

    private let lock = NSLock()
    private var events: [Event] = []

    func add(_ path: String, _ ended: DiskImageOpenResponse.Status?) {
        lock.withLock { events.append(Event(path: path, ended: ended)) }
    }

    var all: [Event] { lock.withLock { events } }
}

/// Waits until `condition` holds, failing past `seconds` instead of waiting for good.
private func waitFor(seconds: Double = 10, _ condition: () async -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(seconds)
    while !(await condition()) {
        guard ContinuousClock.now < deadline else {
            Issue.record("waited \(seconds) s for a condition that never held")
            throw CancellationError()
        }
        try await Task.sleep(for: .milliseconds(5))
    }
}

/// A switch a stand-in hdiutil reads or sets.
private final class HangSwitch: @unchecked Sendable {
    private let lock = NSLock()
    private var on: Bool

    init(_ on: Bool) {
        self.on = on
    }

    var isOn: Bool {
        get { lock.withLock { on } }
        set { lock.withLock { on = newValue } }
    }
}

private struct Answers {
    var encrypted = false
    var licence = false
    var attach: @Sendable (Int) async -> HdiutilResult
}

private func setUp(_ answers: Answers) -> (opener: DiskImageOpener, recorder: Recorder) {
    let recorder = Recorder()
    let opener = DiskImageOpener(
        runHdiutil: { args in
            recorder.call(args)
            switch args[0] {
            case "isencrypted":
                return ok(plist("<key>encrypted</key>\n<\(answers.encrypted ? "true" : "false")/>"))
            case "imageinfo":
                return ok(plist("<key>Software License Agreement</key>\n<\(answers.licence ? "true" : "false")/>"))
            default:
                return await answers.attach(recorder.attachCount())
            }
        },
        openWithDiskImageMounter: { path in recorder.handOff(path.string) },
        onMounted: { recorder.didMount() })
    return (opener, recorder)
}

@Suite struct DiskImageOpenerTests {
    @Test func mountsTheImageWithoutAFinderWindowAndSaysWhereItsDiskIs() async {
        let (opener, recorder) = setUp(Answers { _ in ok(attachOutput("/Volumes/Install")) })
        let response = await opener.open("/Users/demo/Install.dmg")
        #expect(response == DiskImageOpenResponse(status: .opened, volumePath: "/Volumes/Install", reason: nil))
        #expect(recorder.calls.last == ["attach", "-plist", "-noautoopen", "/Users/demo/Install.dmg"])
        #expect(recorder.mountedCount == 1)
    }

    @Test func opensTheFirstVolumeByNameWhenTheImageHasSeveral() async {
        let (opener, _) = setUp(
            Answers { _ in ok(attachOutput("/Volumes/Tools 10", "/Volumes/Tools 9", "/Volumes/apps")) })
        #expect(await opener.open("/Users/demo/Bundle.dmg").volumePath == "/Volumes/apps")
    }

    @Test func handsAnImageThatAsksForAPasswordToDiskImageMounterWithoutMountingIt() async {
        let (opener, recorder) = setUp(
            Answers(encrypted: true) { _ in ok(attachOutput("/Volumes/Secret")) })
        let response = await opener.open("/Users/demo/Secret.dmg")
        #expect(response == DiskImageOpenResponse(status: .handedOff, volumePath: nil, reason: nil))
        #expect(recorder.handOffs == ["/Users/demo/Secret.dmg"])
        // Only the check that never asks for the password ran.
        #expect(recorder.firstWords == ["isencrypted"])
    }

    @Test func handsAnImageWithALicenceToAgreeToToDiskImageMounter() async {
        let (opener, recorder) = setUp(
            Answers(licence: true) { _ in ok(attachOutput("/Volumes/Licensed")) })
        #expect(await opener.open("/Users/demo/Licensed.dmg").status == .handedOff)
        #expect(recorder.handOffs.count == 1)
        #expect(recorder.firstWords == ["isencrypted", "imageinfo"])
    }

    @Test func handsItOverWhenHdiutilGivesUpOnAQuestionTheChecksDidntForesee() async {
        let (opener, recorder) = setUp(Answers { _ in failed("hdiutil: attach canceled\n") })
        #expect(await opener.open("/Users/demo/Odd.dmg").status == .handedOff)
        #expect(recorder.handOffs.count == 1)
        #expect(recorder.mountedCount == 0)
    }

    @Test func saysWhyAnImageCouldntBeMounted() async {
        let (opener, recorder) = setUp(
            Answers { _ in failed("hdiutil: attach failed - no mountable file systems\n") })
        let response = await opener.open("/Users/demo/Broken.dmg")
        #expect(
            response
                == DiskImageOpenResponse(status: .failed, volumePath: nil, reason: "no mountable file systems"))
        #expect(recorder.handOffs.isEmpty)
    }

    @Test func anImageWithNoMountPointFails() async {
        let (opener, _) = setUp(Answers { _ in ok(attachOutput()) })
        #expect(
            await opener.open("/Users/demo/Empty.dmg")
                == DiskImageOpenResponse(status: .failed, volumePath: nil, reason: "no mountable file systems"))
    }

    @Test func doesNothingForAnImageOpenedAgainWhileItIsBeingMounted() async throws {
        let gate = Gate()
        let (opener, recorder) = setUp(
            Answers { attempt in
                // The first attach waits until it is let go; later ones answer at once.
                if attempt == 1 { await gate.wait() }
                return ok(attachOutput("/Volumes/Install"))
            })

        let first = Task { await opener.open("/Users/demo/Install.dmg") }
        while !(await gate.isWaiting) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await opener.open("/Users/demo/Install.dmg").status == .busy)
        #expect(recorder.firstWords.filter { $0 == "attach" }.count == 1)
        await gate.open()
        #expect(await first.value.status == .opened)
        // Once mounted it can be opened again: its disk opens once more.
        #expect(await opener.open("/Users/demo/Install.dmg").status == .opened)
    }

    // Stop while an image is being opened (its share stopped answering, here an attach that waits until stopped):
    // nothing more is run for it, it isn't handed to DiskImageMounter, the Activity list hears it began and was
    // stopped, and it can be opened again at once, which mounts it.
    @Test(.timeLimit(.minutes(1))) func stopEndsAnOpenAndTheImageCanBeOpenedAgain() async throws {
        let events = OpeningEvents()
        let recorder = Recorder()
        let hangs = HangSwitch(true)
        let opener = DiskImageOpener(
            runHdiutil: { args in
                recorder.call(args)
                switch args[0] {
                case "isencrypted": return ok(plist("<key>encrypted</key>\n<false/>"))
                case "imageinfo": return ok(plist("<key>Software License Agreement</key>\n<false/>"))
                default:
                    guard hangs.isOn else { return ok(attachOutput("/Volumes/Install")) }
                    // As the real run answers once Stop cancels it; past 30 s the test has failed, and it ends.
                    do { try await Task.sleep(for: .seconds(30)) } catch { return .stopped }
                    return failed("hdiutil: attach failed - never stopped\n")
                }
            },
            openWithDiskImageMounter: { path in recorder.handOff(path.string) }, onMounted: { recorder.didMount() },
            onOpening: { path, ended in events.add(path.string, ended) })
        let image: DiskPath = "/Users/demo/Install.dmg"
        let first = Task { await opener.open(image) }
        try await waitFor { recorder.firstWords.contains("attach") }
        #expect(await opener.open(image).status == .busy)
        await opener.stop(image)
        #expect(await first.value == DiskImageOpenResponse(status: .stopped))
        #expect(recorder.handOffs.isEmpty && recorder.mountedCount == 0)
        #expect(events.all == [.init(path: image.string, ended: nil), .init(path: image.string, ended: .stopped)])
        hangs.isOn = false
        #expect(await opener.open(image).status == .opened)
        #expect(recorder.mountedCount == 1)
    }

    // Stopped during a check before the attach, nothing more is run; a run that failed as Stop landed ("attach
    // canceled", which otherwise means a question it would have asked) isn't handed to DiskImageMounter.
    @Test(.timeLimit(.minutes(1))) func stopDuringACheckRunsNothingMoreAndHandsNothingOff() async throws {
        let recorder = Recorder()
        let started = HangSwitch(false)
        let opener = DiskImageOpener(
            runHdiutil: { args in
                recorder.call(args)
                started.isOn = true
                // A run that doesn't heed the cancel, and fails as the tool told to stop does; past 30 s the test has
                // failed, and it ends.
                let deadline = ContinuousClock.now + .seconds(30)
                while !Task.isCancelled, ContinuousClock.now < deadline {
                    try? await Task.sleep(for: .milliseconds(5))
                }
                return failed("hdiutil: attach canceled\n")
            },
            openWithDiskImageMounter: { path in recorder.handOff(path.string) }, onMounted: { recorder.didMount() })
        let open = Task { await opener.open("/Users/demo/Slow.dmg") }
        try await waitFor { started.isOn }
        await opener.stop("/Users/demo/Slow.dmg")
        #expect(await open.value.status == .stopped)
        #expect(recorder.firstWords == ["isencrypted"])
        #expect(recorder.handOffs.isEmpty)
    }

    // Stop for an image not being opened, or spelled otherwise than the one being opened, does nothing.
    @Test(.timeLimit(.minutes(1))) func stopForAnotherImageDoesNothing() async throws {
        let gate = Gate()
        let (opener, _) = setUp(
            Answers { _ in
                await gate.wait()
                return ok(attachOutput("/Volumes/Install"))
            })
        let open = Task { await opener.open("/Users/demo/caf\u{E9}.dmg") }
        try await waitFor { await gate.isWaiting }
        await opener.stop("/Users/demo/cafe\u{301}.dmg")
        await opener.stop("/Users/demo/Other.dmg")
        await gate.open()
        #expect(await open.value.status == .opened)
    }

    // Two images whose names differ only in how an accent is spelled, which a disk can keep side by side, are two
    // images: one being mounted doesn't hold the other back.
    @Test func anImageNamedLikeTheOneBeingMountedButSpelledOtherwiseIsMounted() async throws {
        let gate = Gate()
        let (opener, recorder) = setUp(
            Answers { attempt in
                if attempt == 1 { await gate.wait() }
                return ok(attachOutput("/Volumes/Install"))
            })

        let first = Task { await opener.open("/Users/demo/caf\u{E9}.dmg") }
        while !(await gate.isWaiting) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await opener.open("/Users/demo/cafe\u{301}.dmg").status == .opened)
        #expect(recorder.firstWords.filter { $0 == "attach" }.count == 2)
        await gate.open()
        #expect(await first.value.status == .opened)
    }
}
