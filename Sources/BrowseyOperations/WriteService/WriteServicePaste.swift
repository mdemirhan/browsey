// The write slot a paste claims, the service's own events around it, and the paste itself
// (`executeCopyPasteFromAnalysis`, unless `WriteServiceDependencies.executeCopyPaste` stands in for it).
import BrowseyFoundation
import Foundation
import os

/// A paste to run from its review's report, with the review's choices resolved.
public struct CopyPasteExecution: Sendable {
    public var operationId: String
    public var report: CopyPasteAnalysisReport
    public var policy: CopyPastePolicy
    public var overrides: [CopyPasteNodeOverride]?
    public var resolvedNodes: [ResolvedCopyPasteNode]
    public var signal: StopSignal
    /// Sends a progress event to the service's listeners. The service holds the terminal event (`result != nil`) until
    /// the executor returns and the write slot is released, then delivers it so listeners can start a follow-up write
    /// right away.
    public var emit: @Sendable (CopyPasteProgressEvent) -> Void
    public var fileSystem: any WriteServiceFileSystem
    public var writeJournal: (any WriteJournal)?
    public var now: @Sendable () -> Date
    /// Registers a question (before the event announcing it goes out) and returns its answer to come.
    public var requestResolution: @Sendable (CopyPasteRuntimeConflict) -> RuntimeAnswer
    /// An answer given for the rest of the operation that suits this conflict, or nil.
    public var autoResolve: @Sendable (CopyPasteRuntimeConflict) -> CopyPasteChoice?
}

/// Runs a paste (`executeCopyPasteFromAnalysis`): its progress events go out through `emit`, and the final event (with
/// `result != nil`) is held by `WriteService` until this closure returns and the write slot is released.
/// Throwing makes the service report the whole paste as failed (or cancelled, once stopped).
public typealias CopyPasteExecutor = @Sendable (CopyPasteExecution) async throws -> Void

/// The engine itself.
let engineCopyPasteExecutor: CopyPasteExecutor = { execution in
    await executeCopyPasteFromAnalysis(
        CopyPasteRun(
            operationId: execution.operationId, report: execution.report, mode: execution.report.mode,
            policy: execution.policy, overrides: execution.overrides ?? [], fileSystem: execution.fileSystem,
            now: execution.now, signal: execution.signal, resolvedNodes: execution.resolvedNodes,
            emit: execution.emit, requestResolution: execution.requestResolution,
            autoResolve: execution.autoResolve, writeJournal: execution.writeJournal))
}

extension WriteService {
    /// Starts pasting from the report of a finished review, with the review's choices. Refused while another write
    /// runs.
    public func startCopyPaste(
        report: CopyPasteAnalysisReport, policy: CopyPastePolicy, overrides: [CopyPasteNodeOverride]? = nil
    ) throws -> CopyPasteOperationHandle {
        let (operationId, signal) = try state.withLock { state in
            if state.activeOperationId != nil {
                throw OperationError(WriteServiceMessages.writeOperationBusy)
            }
            let operationId = nextOperationId(&state)
            let signal = StopSignal()
            state.signals[operationId] = signal
            state.activeOperationId = operationId
            return (operationId, signal)
        }
        emit(
            CopyPasteProgressEvent(
                operationId: operationId, analysisId: report.analysisId, mode: report.mode, status: .queued,
                completedItemCount: 0, totalItemCount: 0, completedByteCount: 0, totalBytes: nil,
                currentSourcePath: nil, currentDestinationPath: nil, runtimeConflict: nil, result: nil))
        Task.detached { [self] in
            await executeActiveOperation(operationId, report, policy, overrides, signal)
        }
        return CopyPasteOperationHandle(operationId: operationId, status: .queued)
    }

    private func executeActiveOperation(
        _ operationId: String, _ report: CopyPasteAnalysisReport, _ policy: CopyPastePolicy,
        _ overrides: [CopyPasteNodeOverride]?, _ signal: StopSignal
    )
        async
    {
        let release = { [self] in
            state.withLock { state in
                state.pendingResolutions[operationId] = nil
                state.standingResolutions[operationId] = nil
                state.signals[operationId] = nil
                if state.activeOperationId == operationId {
                    state.activeOperationId = nil
                }
            }
        }
        defer { release() }
        let terminal = OSAllocatedUnfairLock<CopyPasteProgressEvent?>(initialState: nil)
        do {
            let fileSystem = fileSystem
            let resolvedNodes = try await Self.withRoomForDepth(name: "Browsey paste plan") {
                try resolveAnalysisWithPolicy(
                    report: report, policy: policy, overrides: overrides ?? [], fileSystem: fileSystem)
            }
            try await executeCopyPaste(
                CopyPasteExecution(
                    operationId: operationId, report: report, policy: policy,
                    overrides: overrides, resolvedNodes: resolvedNodes, signal: signal,
                    emit: { [weak self] event in
                        if event.status.isTerminal {
                            terminal.withLock { if $0 == nil { $0 = event } }
                        } else {
                            self?.emit(event)
                        }
                    },
                    fileSystem: fileSystem, writeJournal: writeJournal, now: now,
                    requestResolution: { [weak self] conflict in
                        self?.registerQuestion(operationId, conflict) ?? .immediate(nil)
                    },
                    autoResolve: { [weak self] conflict in self?.standingAnswer(operationId, conflict) }))
        } catch {
            let failure = failureEvent(
                operationId, report, error: error, cancelled: isAbortError(error) || signal.isStopped)
            terminal.withLock { if $0 == nil { $0 = failure } }
        }
        // Release the write slot before emitting the terminal event so subscribers reacting to completion can start
        // the next write at once.
        release()
        if let end = terminal.withLock({ $0 }) {
            emit(end)
        }
    }

    /// The event a paste that threw ends with: "cancelled" once stopped, else "failed" with every item failed.
    private func failureEvent(
        _ operationId: String, _ report: CopyPasteAnalysisReport, error: any Error, cancelled: Bool
    ) -> CopyPasteProgressEvent {
        let message = errorMessage(error)
        var result: CopyPasteOperationResult?
        if !cancelled {
            result = CopyPasteOperationResult(
                operationId: operationId, mode: report.mode, status: .failed,
                destinationDirectoryPath: report.destinationDirectoryPath, startedAt: now(), finishedAt: now(),
                summary: CopyPasteOperationSummary(
                    topLevelItemCount: report.summary.topLevelItemCount, totalItemCount: report.summary.totalNodeCount,
                    completedItemCount: 0, failedItemCount: report.nodes.count, skippedItemCount: 0,
                    cancelledItemCount: 0, completedByteCount: 0, totalBytes: report.summary.totalBytes),
                items: report.nodes.map {
                    CopyPasteItemResult(
                        sourcePath: $0.sourcePath, destinationPath: $0.destinationPath, sourceKind: $0.sourceKind,
                        status: .failed, error: message)
                },
                error: message)
        }
        return CopyPasteProgressEvent(
            operationId: operationId, analysisId: report.analysisId, mode: report.mode,
            status: cancelled ? .cancelled : .failed, completedItemCount: 0,
            totalItemCount: report.summary.totalNodeCount, completedByteCount: 0,
            totalBytes: report.summary.totalBytes, currentSourcePath: nil, currentDestinationPath: nil,
            runtimeConflict: nil, result: result)
    }
}
