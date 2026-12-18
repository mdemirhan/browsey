import BrowseyFoundation
import Foundation

public typealias WriteOperationStatus = CopyPasteOperationStatus

extension CopyPasteOperationStatus {
    /// It finished, failed, stopped or partly worked.
    public var isTerminal: Bool {
        self == .completed || self == .failed || self == .cancelled || self == .partial
    }
}

/// An item of a finished operation, as a window hears of it.
public struct WriteOperationItem: Equatable, Sendable {
    public var sourcePath: DiskPath?
    public var destinationPath: DiskPath?
    public var status: CopyPasteItemResult.Status
    public var error: String?
    public var skipReason: CopyPasteItemResult.SkipReason?
    /// It couldn't go to the Trash because its disk has none: it can only be deleted immediately.
    public var noTrash: Bool
    /// For a folder: how many items inside it failed.
    public var childFailureCount: Int?
    /// A completed item with something to know about it: `error` says what.
    public var note: Bool
    /// In a paste that copied some items and moved others: what this one did.
    public var mode: CopyPasteMode?

    public init(
        sourcePath: DiskPath?, destinationPath: DiskPath?, status: CopyPasteItemResult.Status, error: String? = nil,
        skipReason: CopyPasteItemResult.SkipReason? = nil, noTrash: Bool = false, childFailureCount: Int? = nil,
        note: Bool = false, mode: CopyPasteMode? = nil
    ) {
        self.mode = mode
        self.sourcePath = sourcePath
        self.destinationPath = destinationPath
        self.status = status
        self.error = error
        self.skipReason = skipReason
        self.noTrash = noTrash
        self.childFailureCount = childFailureCount
        self.note = note
    }

    /// A paste's item, without what only the copy engine uses.
    public init(_ item: CopyPasteItemResult) {
        self.init(
            sourcePath: item.sourcePath, destinationPath: item.destinationPath, status: item.status, error: item.error,
            skipReason: item.skipReason, childFailureCount: item.childFailureCount, mode: item.mode)
    }

    /// The item as `WriteEffects` looks at it.
    public var effect: WriteEffectItem {
        // path-border
        WriteEffectItem(
            sourcePath: sourcePath?.string, destinationPath: destinationPath?.string, status: status, mode: mode)
    }
}

/// How an operation ended, as a window hears of it.
public struct WriteOperationResult: Equatable, Sendable {
    public var operationId: String
    public var action: WriteOperationAction
    /// A paste's: whether it copied the items or moved them (a paste after Cut).
    public var mode: CopyPasteMode?
    public var status: WriteOperationStatus
    public var targetPath: DiskPath?
    public var startedAt: Date
    public var finishedAt: Date
    public var summary: CopyPasteOperationSummary
    public var items: [WriteOperationItem]
    /// Where the items a Replace moved out of the way went in the Trash.
    public var trashedPaths: [DiskPath]?
    /// Where the items a Replace removed were: another item is at each path now.
    public var replacedPaths: [DiskPath]?
    public var error: String?

    public init(
        operationId: String, action: WriteOperationAction, mode: CopyPasteMode? = nil, status: WriteOperationStatus,
        targetPath: DiskPath?, startedAt: Date, finishedAt: Date, summary: CopyPasteOperationSummary,
        items: [WriteOperationItem], trashedPaths: [DiskPath]? = nil, replacedPaths: [DiskPath]? = nil, error: String?
    ) {
        self.operationId = operationId
        self.action = action
        self.mode = mode
        self.status = status
        self.targetPath = targetPath
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.summary = summary
        self.items = items
        self.trashedPaths = trashedPaths
        self.replacedPaths = replacedPaths
        self.error = error
    }

    /// Whether the write gave items new paths: a rename or move, a paste that moved what was cut, or one that moved
    /// some of its items and copied others.
    public var movedItems: Bool {
        WriteEffects.movedItems(action, cut: mode == .cut, items: items.map(\.effect))
    }

    /// `pathsChangedByWrite`: what the operation changed, outermost paths only.
    public var changedPaths: [String] {
        // path-border
        WriteEffects.pathsChangedByWrite(
            targetPath: targetPath?.string, items: items.map { ($0.sourcePath?.string, $0.destinationPath?.string) },
            trashedPaths: (trashedPaths ?? []).map(\.string))
    }

    /// The items the windows other than the operation's own need.
    public var itemsForOtherWindows: [WriteOperationItem] {
        let indexed = items.enumerated().map { IndexedItem(index: $0.offset, item: $0.element) }
        // path-border
        return WriteEffects.itemsForOtherWindows(action: action, targetPath: targetPath?.string, items: indexed)
            .map { items[$0.index] }
    }

    private struct IndexedItem: WrittenItem {
        var index: Int
        var item: WriteOperationItem
        var sourcePath: String? { item.sourcePath?.string }  // path-border
        var destinationPath: String? { item.destinationPath?.string }  // path-border
        var status: WriteItemEndStatus { item.status }
        var mode: ClipboardMode? { item.mode }
    }
}

/// How a running operation is doing, as every window hears it.
public struct WriteOperationEvent: Equatable, Sendable {
    public var operationId: String
    public var action: WriteOperationAction
    public var status: WriteOperationStatus
    public var completedItemCount: Int
    public var totalItemCount: Int
    public var completedByteCount: Int64
    public var totalBytes: Int64?
    public var currentSourcePath: DiskPath?
    public var currentDestinationPath: DiskPath?
    /// The question the operation waits on (`awaiting_resolution`).
    public var runtimeConflict: CopyPasteRuntimeConflict?
    /// How it ended, with its last event.
    public var result: WriteOperationResult?
    /// A paste that has copied all it will and is still running: it writes a move's copies out to their disk and
    /// removes the originals (`CopyPasteProgressEvent.finishing`).
    public var finishing: Bool
    /// A paste's mode: a Cut and Paste moves (`.cut`); a paste of both is `.copy`. Nil for other operations.
    public var mode: CopyPasteMode?

    public init(
        operationId: String, action: WriteOperationAction, status: WriteOperationStatus, completedItemCount: Int = 0,
        totalItemCount: Int = 0, completedByteCount: Int64 = 0, totalBytes: Int64? = nil,
        currentSourcePath: DiskPath? = nil, currentDestinationPath: DiskPath? = nil,
        runtimeConflict: CopyPasteRuntimeConflict? = nil, result: WriteOperationResult? = nil, finishing: Bool = false,
        mode: CopyPasteMode? = nil
    ) {
        self.mode = mode
        self.finishing = finishing
        self.operationId = operationId
        self.action = action
        self.status = status
        self.completedItemCount = completedItemCount
        self.totalItemCount = totalItemCount
        self.completedByteCount = completedByteCount
        self.totalBytes = totalBytes
        self.currentSourcePath = currentSourcePath
        self.currentDestinationPath = currentDestinationPath
        self.runtimeConflict = runtimeConflict
        self.result = result
    }

    /// The window's view of a write service event.
    public static func of(_ event: CopyPasteProgressEvent, action: WriteOperationAction) -> WriteOperationEvent {
        let result = event.result.map { result in
            WriteOperationResult(
                operationId: result.operationId, action: action, mode: result.mode, status: result.status,
                targetPath: result.destinationDirectoryPath, startedAt: result.startedAt, finishedAt: result.finishedAt,
                summary: result.summary, items: result.items.map(WriteOperationItem.init),
                trashedPaths: result.trashedPaths, replacedPaths: result.replacedPaths, error: result.error)
        }
        return WriteOperationEvent(
            operationId: event.operationId, action: action, status: event.status,
            completedItemCount: event.completedItemCount, totalItemCount: event.totalItemCount,
            completedByteCount: event.completedByteCount, totalBytes: event.totalBytes,
            currentSourcePath: event.currentSourcePath, currentDestinationPath: event.currentDestinationPath,
            runtimeConflict: event.runtimeConflict, result: result, finishing: event.finishing, mode: event.mode)
    }

    /// All of it but the result's items those windows don't need.
    public var forOtherWindows: WriteOperationEvent {
        guard var result else { return self }
        result.items = result.itemsForOtherWindows
        var event = self
        event.result = result
        return event
    }
}

/// An operation handed to a window because the one that started it closed: its latest
/// progress (nil before any was reported; its end, when it ended before the window heard of it), and the cut it
/// clears from the clipboard when it is done.
public struct WriteOperationAdoption: Equatable, Sendable {
    public var operationId: String
    public var event: WriteOperationEvent?
    public var clearsCutClipboard: String?

    public init(operationId: String, event: WriteOperationEvent?, clearsCutClipboard: String? = nil) {
        self.operationId = operationId
        self.event = event
        self.clearsCutClipboard = clearsCutClipboard
    }
}
