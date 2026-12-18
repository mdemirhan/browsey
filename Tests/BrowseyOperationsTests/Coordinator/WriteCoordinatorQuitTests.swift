// Quitting while an operation runs, starting a paste, writing alone (the retries of crash recovery) and questions
// during a paste. A Trash stopped at quit, which counts every item it never reached, is tested on the Trash itself in
// Tests/BrowseyOperationsTests/LocalOperations/LocalOperationsCoordinatorTests.swift.
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyOperations

@MainActor
@Suite struct WriteCoordinatorQuitTests {
    nonisolated private static func block(_ semaphore: DispatchSemaphore) {
        semaphore.wait()
    }

    // MARK: quitting during an operation

    @Test(.localOperationHang) func stopsARunningDeleteAndWaitsForItToFinishBeforeShutdownReturns() async throws {
        // Delete Immediately itself, held on its first item.
        let firstItem = HeldCall()
        let fileSystem = TestLocalFileSystem.stub()
        fileSystem.lstatImpl = { _ in Stats.file() }
        fileSystem.rmImpl = { path, _, _ in
            if path.string.hasSuffix("/a.txt") { firstItem.hold() }
        }
        let coordinator = WriteCoordinator.local(fileSystem, homePath: "/Users/demo")
        let window = TestWindow()
        try await coordinator.deleteImmediately(
            paths: ["/Users/demo/.Trash/a.txt", "/Users/demo/.Trash/b.txt"], window: window)
        await firstItem.begun()
        // Let go also when the test stops early, or the delete's thread waits for good.
        defer { firstItem.release() }
        #expect(coordinator.activeOperation == ActiveWriteOperation(operationId: "write-op-1", kind: .delete))

        var shutDown = false
        let shutdown = Task {
            await coordinator.shutDown()
            shutDown = true
        }
        // As far as it goes on its own: quitting waits for the item.
        await drainMainQueue()
        // Still on the first item: quitting waits for it.
        #expect(!shutDown)
        // Nothing new starts while the app is quitting.
        #expect(throws: WriteCoordinatorError.quitting) {
            try Coordinators.heldLocalOperation(coordinator, window, gate: TestGate(), action: .trash)
        }

        firstItem.release()
        await shutdown.value

        // It stopped after the current item, and its end was sent before shutdown finished.
        #expect(fileSystem.calls.rm.map(\.0) == ["/Users/demo/.Trash/a.txt"])
        let terminal = try #require(window.end(of: "write-op-1"))
        #expect(terminal.status == .partial)
        // Every item it never reached is counted, not only the next one.
        #expect(terminal.result?.error == "Stopped after 1 item was deleted.")
        #expect(terminal.result?.summary.completedItemCount == 1)
        #expect(terminal.result?.summary.cancelledItemCount == 1)
        #expect(terminal.result?.summary.topLevelItemCount == 2)
        #expect(coordinator.activeOperation == nil)
    }

    // A disk that stops answering (a network share gone away) mustn't keep the app from quitting. The operation here
    // never stops by itself: a quit that waited for it is caught by the time limit, and one that waited its usual 15 s
    // instead of the 50 ms asked by the clock, which is loose enough for a busy Mac.
    @Test(.timeLimit(.minutes(1))) func stopsWaitingForAnOperationThatDoesntStop() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
        let window = TestWindow()
        let never = TestGate()
        try Coordinators.heldLocalOperation(coordinator, window, gate: never, action: .deleteImmediately)
        _ = try await Coordinators.waitFor { never.waiting ? true : nil }

        let started = ContinuousClock.now
        await coordinator.shutDown(maxWaitMs: 50)
        #expect(ContinuousClock.now - started < .seconds(10))

        never.open()
    }

    @Test func cancelsARunningMoveAndWaitsForTheWriteServiceToSayItStopped() async throws {
        let service = StubWriteService()
        let coordinator = WriteCoordinator(writeService: service, fileSystem: TestLocalFileSystem.stub())
        let window = TestWindow()
        try await Coordinators.startPaste(coordinator, window)
        service.emit(Coordinators.event(.running, mode: .cut))
        #expect(coordinator.activeOperation == ActiveWriteOperation(operationId: "copy-op-1", kind: .move))

        var shutDown = false
        let shutdown = Task {
            await coordinator.shutDown()
            shutDown = true
        }
        _ = try await Coordinators.waitFor { service.calls.cancelOperation == ["copy-op-1"] ? true : nil }
        await drainMainQueue()
        #expect(!shutDown)

        service.emit(Coordinators.event(.cancelled))
        await shutdown.value
        #expect(shutDown)
        #expect(window.progress.last?.operationId == "copy-op-1")
        #expect(window.progress.last?.status == .cancelled)
    }

    @Test func namesACopyAsACopy() async throws {
        let service = StubWriteService()
        let coordinator = WriteCoordinator(writeService: service, fileSystem: TestLocalFileSystem.stub())
        #expect(coordinator.activeOperation == nil)

        try await Coordinators.startPaste(coordinator, TestWindow())
        service.emit(Coordinators.event(.running))
        #expect(coordinator.activeOperation == ActiveWriteOperation(operationId: "copy-op-1", kind: .copy))
        service.emit(Coordinators.event(.completed))
        _ = try await Coordinators.waitFor { coordinator.activeOperation == nil ? true : nil }
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // MARK: starting a paste

    @Test func doesntHoldTheWriteSlotForAPasteThatEndedBeforeItsStartReturned() async throws {
        try await withTemporaryDirectory(prefix: "browsey-early-end") { root in
            try Data("a".utf8).write(to: root.appending("a.txt"))
            try FileManager.default.createDirectory(at: root.appending("target"), withIntermediateDirectories: false)
            // A paste that fails as soon as it runs.
            let service = WriteService(
                WriteServiceDependencies(
                    fileSystem: NativeWriteFileSystem(),
                    executeCopyPaste: { _ in throw OperationError("The disk went away.") }))
            let coordinator = WriteCoordinator(writeService: service, fileSystem: TestLocalFileSystem.stub())
            let window = TestWindow()
            let report = try await Coordinators.analyze(
                coordinator, window, sources: [root.appending("a.txt").path], destination: root.appending("target").path
            )

            let started = try coordinator.startCopyPaste(
                CopyPasteStart(report: report, policy: Coordinators.skipMerge), window: window)

            // The window still hears how it ended, after it has the operation's id.
            #expect(try await Coordinators.end(of: started.operationId, in: window).status == .failed)
            // And the next write is not refused with "Another write operation is already running."
            _ = try await Coordinators.waitFor { coordinator.activeOperation == nil ? true : nil }
            try await Coordinators.analyze(
                coordinator, window, sources: [root.appending("a.txt").path], destination: root.appending("target").path
            )
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    // A write service that ends the paste inside startCopyPaste: the end is sent just after the start's reply.
    @Test func sendsTheEndOfAPasteThatEndedInsideItsStartAfterTheReply() async throws {
        let service = StubWriteService()
        service.startCopyPasteImpl = { _ in
            service.emit(Coordinators.event(.queued))
            service.emit(Coordinators.event(.cancelled))
            return CopyPasteOperationHandle(operationId: "copy-op-1", status: .queued)
        }
        let coordinator = WriteCoordinator(writeService: service, fileSystem: TestLocalFileSystem.stub())
        let window = TestWindow()

        try await Coordinators.startPaste(coordinator, window)
        #expect(window.progress.isEmpty)
        #expect(coordinator.activeOperation == nil)

        #expect(try await Coordinators.end(of: "copy-op-1", in: window).status == .cancelled)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // MARK: writing alone (crash recovery retries)

    @Test func doesntRunWhileAnOperationHoldsTheWriteSlot() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
        let window = TestWindow()
        let gate = TestGate()
        try Coordinators.heldLocalOperation(coordinator, window, gate: gate, action: .deleteImmediately)
        var ran = 0

        #expect(coordinator.runWriteAlone { ran += 1 } == nil)
        #expect(ran == 0)

        gate.open()
        _ = try await Coordinators.end(of: "write-op-1", in: window)
        #expect(
            coordinator.runWriteAlone { () -> String in
                ran += 1
                return "done"
            } == "done")
        #expect(ran == 1)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    @Test func doesntRunWhileARenameIsStillBeingChecked() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
        let gate = TestGate()
        let checking = Task { try await coordinator.prepareWithReservedSlot({ await gate.wait() }, then: { _, _ in }) }
        _ = try await Coordinators.waitFor { gate.waiting ? true : nil }
        var ran = false

        #expect(coordinator.runWriteAlone { ran = true } == nil)
        #expect(!ran)
        // The recovery retry, which asks whether an operation runs, isn't held up by one being checked.
        #expect(!coordinator.isBusy)

        gate.open()
        try await checking.value
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // Between an operation's check and its start the slot stays held: a write alone can't start in between and
    // leave the person's operation refused as busy. What the start queues takes the slot over.
    @Test func doesntRunBetweenAnOperationsCheckAndItsStart() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
        let window = TestWindow()
        let gate = TestGate()
        var ranBefore: Bool?
        let handle = try await coordinator.prepareWithReservedSlot {
        } then: { _, reservation in
            ranBefore = coordinator.runWriteAlone {} != nil
            return try coordinator.queueLocalWriteOperation(action: .rename, window: window, reservation: reservation) {
                _ in await gate.wait()
            }
        }
        #expect(ranBefore == false)
        #expect(coordinator.activeOperation?.operationId == handle.operationId)
        #expect(coordinator.runWriteAlone {} == nil)
        gate.open()
        _ = try await Coordinators.waitFor { coordinator.runWriteAlone {} }
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // A check whose start throws, or queues nothing, frees the slot.
    @Test func aStartThatThrowsFreesTheSlot() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
        await #expect(throws: WriteCoordinatorError.busy) {
            try await coordinator.prepareWithReservedSlot {
            } then: { _, _ in
                throw WriteCoordinatorError.busy
            }
        }
        #expect(coordinator.runWriteAlone {} != nil)
        try await coordinator.prepareWithReservedSlot({}, then: { _, _ in })
        #expect(coordinator.runWriteAlone {} != nil)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    @Test func holdsTheWriteSlotWhileItRunsSoNoOperationStartsAlongside() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
        let window = TestWindow()
        let writing = DispatchSemaphore(value: 0)
        let finish = DispatchSemaphore(value: 0)
        // Both wait on threads of their own, not Swift's shared pool, which the rest of the test needs.
        let alone = Task.detached { [coordinator] in
            await BlockingWork.run {
                coordinator.runWriteAlone {
                    writing.signal()
                    finish.wait()
                } != nil
            }
        }
        await BlockingWork.run { Self.block(writing) }

        #expect(throws: WriteCoordinatorError.busy) {
            try Coordinators.heldLocalOperation(coordinator, window, gate: TestGate(), action: .trash)
        }
        let emptied = await coordinator.emptyTrash { (true, nil) }
        #expect(!emptied.ok)

        finish.signal()
        #expect(await alone.value)
        // Free again once it is done.
        _ = try await Coordinators.waitFor { coordinator.slotHolder == nil ? true : nil }
        let gate = TestGate()
        #expect(try Coordinators.heldLocalOperation(coordinator, window, gate: gate, action: .trash).status == .queued)
        gate.open()
        await coordinator.shutDown(maxWaitMs: 0)
    }

    @Test func freesTheWriteSlotWhenTheWriteFails() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())

        #expect(throws: OperationError.self) {
            try coordinator.runWriteAlone { () throws -> Void in throw OperationError("EIO") }
        }
        #expect(coordinator.runWriteAlone { 1 } == 1)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    @Test func doesntRunOnceTheAppIsQuitting() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
        await coordinator.shutDown(maxWaitMs: 0)
        var ran = false

        #expect(coordinator.runWriteAlone { ran = true } == nil)
        #expect(!ran)
        #expect(!coordinator.runWriteAloneForRecovery(nil) { ran = true })
    }

    // MARK: a write alone that gives way (a copy a crash left being removed)

    /// A write alone that gives way, started on a thread of its own and held inside until `held` is let go; `ended`
    /// once `runWriteAlone` returned.
    private static func givingWayWrite(
        _ coordinator: WriteCoordinator
    ) async -> (held: HeldCall, givingWay: StopSignal, ended: Locked<Bool>) {
        let held = HeldCall()
        let givingWay = StopSignal()
        let ended = Locked(false)
        Thread.detachNewThread {
            _ = coordinator.runWriteAlone(givingWay: givingWay) { held.hold() }
            ended.mutate { $0 = true }
        }
        await held.begun()
        return (held, givingWay, ended)
    }

    // One of the person's writes that finds the slot held by a write alone that gives way stops it and goes ahead at
    // once, with no "busy" refusal: the write alone ending later doesn't free the slot from it, and nothing else
    // starts until it ends.
    @Test func thePersonsWriteStopsAWriteAloneThatGivesWayAndGoesAhead() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
        let window = TestWindow()
        let alone = await Self.givingWayWrite(coordinator)
        defer { alone.held.release() }
        // No operation runs that a window or quitting would name.
        #expect(coordinator.activeOperation == nil)
        #expect(!coordinator.isBusy)

        let gate = TestGate()
        let handle = try Coordinators.heldLocalOperation(coordinator, window, gate: gate, action: .rename)

        #expect(alone.givingWay.isStopped)
        #expect(coordinator.activeOperation?.operationId == handle.operationId)
        alone.held.release()
        _ = try await Coordinators.waitFor { alone.ended.value ? true : nil }
        #expect(coordinator.activeOperation?.operationId == handle.operationId)
        #expect(coordinator.runWriteAlone {} == nil)
        #expect(throws: WriteCoordinatorError.busy) {
            try Coordinators.heldLocalOperation(coordinator, window, gate: TestGate(), action: .trash)
        }

        gate.open()
        #expect(try await Coordinators.end(of: handle.operationId, in: window).status == .completed)
        #expect(coordinator.runWriteAlone { 1 } == 1)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // A paste does the same: its review isn't refused, and stops the write as it starts, as it reads the disk as the
    // paste will find it; its start takes the slot.
    @Test func aPasteStopsAWriteAloneThatGivesWayAndGoesAhead() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
        let window = TestWindow()
        let alone = await Self.givingWayWrite(coordinator)
        defer { alone.held.release() }

        let report = try await Coordinators.analyze(coordinator, window)
        #expect(alone.givingWay.isStopped)
        let handle = try coordinator.startCopyPaste(
            CopyPasteStart(report: report, policy: Coordinators.skipMerge), window: window)

        #expect(coordinator.activeOperation?.operationId == handle.operationId)
        alone.held.release()
        _ = try await Coordinators.waitFor { alone.ended.value ? true : nil }
        #expect(coordinator.activeOperation?.operationId == handle.operationId)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // Undo isn't refused as busy by a write alone that gives way (here there is nothing to undo), but is by one that
    // doesn't.
    @Test func undoIsRefusedAsBusyOnlyByAWriteAloneThatDoesntGiveWay() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
        let alone = await Self.givingWayWrite(coordinator)
        #expect(try await coordinator.prepareUndo(.undo).refusal == .nothing)
        #expect(!alone.givingWay.isStopped)
        alone.held.release()
        _ = try await Coordinators.waitFor { alone.ended.value ? true : nil }

        let held = HeldCall()
        let ended = Locked(false)
        Thread.detachNewThread {
            _ = coordinator.runWriteAlone { held.hold() }
            ended.mutate { $0 = true }
        }
        await held.begun()
        #expect(try await coordinator.prepareUndo(.undo).refusal == .busy)
        #expect(throws: WriteCoordinatorError.busy) {
            try Coordinators.heldLocalOperation(coordinator, TestWindow(), gate: TestGate())
        }
        held.release()
        _ = try await Coordinators.waitFor { ended.value ? true : nil }
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // Quitting stops a write alone that gives way and doesn't wait for it, though the item it is on doesn't end
    // (a disk that stopped answering): what it leaves is for a later try. Nothing starts after.
    @Test(.timeLimit(.minutes(1))) func quittingStopsAWriteAloneThatGivesWayWithoutWaitingForIt() async throws {
        let coordinator = WriteCoordinator(writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
        let alone = await Self.givingWayWrite(coordinator)
        defer { alone.held.release() }

        // With its usual 15 s: a quit that waited for the write would take them all.
        let started = ContinuousClock.now
        await coordinator.shutDown()

        #expect(ContinuousClock.now - started < .seconds(10))
        #expect(alone.givingWay.isStopped)
        #expect(!alone.ended.value)
        #expect(coordinator.runWriteAlone {} == nil)
        alone.held.release()
        _ = try await Coordinators.waitFor { alone.ended.value ? true : nil }
        #expect(coordinator.runWriteAlone {} == nil)
    }

    // MARK: questions during a paste

    @Test func passesOnAQuestionAboutAnItemDatedBefore1970() async throws {
        let service = StubWriteService()
        let coordinator = WriteCoordinator(writeService: service, fileSystem: TestLocalFileSystem.stub())
        let window = TestWindow()
        try await Coordinators.startPaste(coordinator, window)
        var conflict = Coordinators.conflict("conflict-old")
        // 1 January 1950.
        conflict.currentDestinationFingerprint.mtimeMs = -631_152_000_000

        service.emit(Coordinators.event(.awaitingResolution, runtimeConflict: conflict))

        #expect(window.progress.last?.status == .awaitingResolution)
        #expect(window.progress.last?.runtimeConflict?.conflictId == "conflict-old")
        #expect(service.calls.resolveRuntimeConflict.isEmpty)
        await coordinator.shutDown(maxWaitMs: 0)
    }
}
