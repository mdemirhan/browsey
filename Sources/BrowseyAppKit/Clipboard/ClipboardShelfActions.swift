// Gathering on the clipboard: Add to Copied Items and Add to Cut Items, with the question an item of a name already
// there asks; Remove from Clipboard; an item switched between copied and cut; Use This One Instead; Put Back; the
// sidecars a clipboard command takes along; and the notification when cut items left it with nothing else said
import AppKit
import BrowseyFoundation

/// The question an Add asks when an item it brings has the name of one on the clipboard: Keep Both (Return), Use This
/// One, or Don't Add (Escape). Tests answer it themselves.
@MainActor
enum ClipboardClashQuestion {
    static var ask: @MainActor (_ clashes: [ClipboardNameClash], _ window: NSWindow?) async -> ClipboardClashAnswer = {
        clashes, window in
        guard let window = InWindowAlerts.host(window) else { return .keepBoth }
        return await InWindowAlerts.ask(
            title: ClipboardTexts.clashTitle(clashes), message: ClipboardTexts.clashMessage(clashes),
            buttons: [
                AlertButtonSpec(ClipboardTexts.clashDontAddTitle(clashes), .plain, answer: .dontAdd),
                AlertButtonSpec(ClipboardTexts.clashUseTitle(clashes), .plain, answer: .useThisOne),
                AlertButtonSpec(ClipboardTexts.clashKeepBothTitle, .default, answer: .keepBoth),
            ], escape: .dontAdd, in: window)
    }
}

/// Cut items left the clipboard and nothing else says they went: their disk was ejected, they were dragged to another
/// app, or Empty Trash erased them. One notification names them. A Move to Trash or a Delete has its own, which
/// names the item, so nothing more is said for those.
@MainActor
enum CutItemsLeftNotice {
    /// Shows it in `window` when cut items of `before` are no longer on `after`, the clipboard that took its place.
    static func show(from before: CopyPasteClipboard, to after: CopyPasteClipboard, in window: NSWindow?) {
        guard let message = ClipboardTexts.cutItemsLeftMessage(from: before, to: after) else { return }
        NotificationOverlay.push(.info, title: message, in: window)
    }
}

extension TabClipboard {
    /// Add to Copied Items, Add to Cut Items: `paths` join what is on the clipboard, to be copied or moved as `mode`
    /// says; on an empty clipboard it is a Copy or a Cut. An item there already with the other intent switches. An
    /// item whose name another on the clipboard has is asked about first, once for all of them. A picture brings the
    /// sidecars the Previews view folds into it, as Copy and Cut do; one a picture left with the other intent shares
    /// stays as it is.
    func addToClipboard(_ mode: ClipboardMode, paths: [String], entries: [DiskPath: ClipboardSourceEntry]) {
        guard let tab, !paths.isEmpty else { return }
        let contents = tab.services.clipboard.contents
        let (carried, kept) = clipboardSidecars(
            with: paths, keptBy: contents.picks.filter { $0.mode != mode }.map(\.path))
        let onClipboard = Set(contents.sourcePaths.map(DiskPath.init))
        let paths =
            paths + carried.filter { !kept.contains(DiskPath($0)) || !onClipboard.contains(DiskPath($0)) }
        let plan = ClipboardRules.planAdd(tab.services.clipboard.contents, mode, paths, entries: entries)
        guard !plan.clashes.isEmpty else {
            finishAdd(mode, paths: paths, entries: entries, answer: .keepBoth)
            return
        }
        Task { @MainActor [weak self] in
            let answer = await ClipboardClashQuestion.ask(plan.clashes, self?.tab?.window)
            self?.finishAdd(mode, paths: paths, entries: entries, answer: answer)
        }
    }

    /// The Add, on the clipboard as it is now: another window may have changed it while the question was open.
    private func finishAdd(
        _ mode: ClipboardMode, paths: [String], entries: [DiskPath: ClipboardSourceEntry],
        answer: ClipboardClashAnswer
    ) {
        guard let tab else { return }
        let clipboard = tab.services.clipboard
        let current = clipboard.contents
        let plan = ClipboardRules.planAdd(current, mode, paths, entries: entries)
        let stamp = WindowWriteActions.clipboardStamp()
        let (added, report) = ClipboardRules.applyAdd(plan, to: current, answer: answer, stamp: stamp)
        // A sidecar is moved only with every picture of its, copied while one stays.
        let next = settlingSidecarIntents(added, of: paths, at: stamp)
        if next != current {
            // An Add puts files on the clipboard, as a Copy does: other apps paste the list as it is now.
            clipboard.set(next, from: tab.windowID, systemWrite: .always)
            tab.clipboardChanged()
        }
        if let message = ClipboardTexts.addMessage(report, clipboard: next) {
            let changed = !report.added.isEmpty || !report.switched.isEmpty
            NotificationOverlay.push(changed ? .success : .info, title: message, in: tab.window)
        } else if plan.changesNothing && report.leftOff.isEmpty {
            NSSound.beep()
        }
    }

    /// Remove from Clipboard: the items at `paths` come off, a picture's folded sidecars with it unless another of their
    /// pictures stays; the rest stay as they are.
    func removeFromClipboard(_ paths: [String]) {
        guard let tab else { return }
        let clipboard = tab.services.clipboard
        let (carried, kept) = clipboardSidecars(with: paths, keptBy: clipboard.contents.sourcePaths)
        let removing = paths + carried.filter { !kept.contains(DiskPath($0)) }
        // A sidecar a picture still on the clipboard keeps is moved only while every picture of its is.
        let next = settlingSidecarIntents(
            ClipboardRules.removeItems(clipboard.contents, removing), of: paths,
            at: WindowWriteActions.clipboardStamp())
        guard next != clipboard.contents else { return }
        clipboard.set(next, follows: clipboard.contents.capturedAt, from: tab.windowID)
        tab.clipboardChanged()
    }

    /// Copy Instead of Moving, Move Instead of Copying: the items at `paths` are pasted as `mode` says from now on.
    func setClipboardMode(_ paths: [String], to mode: ClipboardMode) {
        guard let tab else { return }
        let clipboard = tab.services.clipboard
        let stamp = WindowWriteActions.clipboardStamp()
        // The sidecars of the pictures switched are moved only while every picture of theirs is.
        let next = settlingSidecarIntents(
            ClipboardRules.setMode(clipboard.contents, paths, to: mode, at: stamp), of: paths, at: stamp)
        guard next != clipboard.contents else { return }
        clipboard.set(next, follows: clipboard.contents.capturedAt, from: tab.windowID)
        tab.clipboardChanged()
    }

    /// Use This One Instead: the item at `path` keeps its name when pasted, and the other of its name takes another.
    func keepClipboardName(of path: String) {
        guard let tab else { return }
        let clipboard = tab.services.clipboard
        let next = ClipboardRules.keepName(clipboard.contents, of: path)
        guard next != clipboard.contents else { return }
        clipboard.set(next, follows: clipboard.contents.capturedAt, from: tab.windowID)
        tab.clipboardChanged()
    }

    /// Put Back: the clipboard built with Add that a Copy or Cut replaced comes back, and the one it replaced is kept
    /// in its place, so a second Put Back swaps them again.
    func putBackClipboard() {
        guard let tab else { return }
        let clipboard = tab.services.clipboard
        guard clipboard.putBack(from: tab.windowID) else { return }
        tab.clipboardChanged()
        NotificationOverlay.push(.success, title: ClipboardTexts.putBackMessage(clipboard.contents), in: tab.window)
    }

    /// A Copy or Cut just replaced a clipboard built with Add: the toast says so, with Put Back.
    func clipboardReplaced(keeping kept: CopyPasteClipboard) {
        guard let tab, let summary = ClipboardRules.describe(tab.services.clipboard.contents) else { return }
        NotificationOverlay.push(
            .success, title: ClipboardTexts.replacedMessage(summary, replaced: kept.picks.count), in: tab.window,
            action: (ClipboardTexts.putBackButton, { [weak self] in self?.putBackClipboard() }))
    }

    /// The sidecars a clipboard command on `paths` takes along (Add to Copied or Cut Items, Remove from Clipboard, Copy
    /// Instead of Moving), as Copy and Cut do (`sidecarsCarried`), and those of them another picture of theirs among
    /// `staying` keeps: a sidecar a RAW and its JPEG share stays on the clipboard, as it was, while either of them
    /// does.
    func clipboardSidecars(with paths: [String], keptBy staying: [String]) -> (carried: [String], kept: Set<DiskPath>) {
        guard let tab else { return ([], []) }
        let carried = tab.sidecarsCarried(with: paths, onlyWhenAllGo: false).map(\.path.string)  // path-border
        guard !carried.isEmpty else { return ([], []) }
        let acted = Set((paths + carried).map(DiskPath.init))
        let others = staying.filter { !acted.contains(DiskPath($0)) }
        guard !others.isEmpty else { return (carried, []) }
        return (carried, Set(tab.sidecarsCarried(with: others, onlyWhenAllGo: false).map(\.path)))
    }

    /// `clipboard` with each sidecar folded into a picture among `paths` to be moved only while every picture of its
    /// is to be moved too, and to be copied otherwise, so a picture left where it is keeps its own: a RAW and its JPEG
    /// share `IMG_0138.xmp`, and with the JPEG alone to be moved, the sidecar is copied. A sidecar not on the
    /// clipboard stays off it.
    func settlingSidecarIntents(_ clipboard: CopyPasteClipboard, of paths: [String], at stamp: String)
        -> CopyPasteClipboard
    {
        guard let tab, clipboard.hasItems else { return clipboard }
        let found = tab.sidecarsWithPictures(of: paths)
        guard !found.isEmpty else { return clipboard }
        // Each item's intent, by its path, looked up once: a Cut of thousands of pictures asks for each twice.
        var intents: [DiskPath: ClipboardMode] = [:]
        for pick in clipboard.picks { intents[DiskPath(pick.path)] = pick.mode }
        var toCopy: [String] = []
        var toMove: [String] = []
        for (sidecar, pictures) in found {
            guard let intent = intents[sidecar.path] else { continue }
            let moves = !pictures.isEmpty && pictures.allSatisfy { intents[$0] == .cut }
            switch (intent, moves) {
            case (.cut, false): toCopy.append(sidecar.path.string)  // path-border
            case (.copy, true): toMove.append(sidecar.path.string)  // path-border
            default: break
            }
        }
        var next = clipboard
        if !toCopy.isEmpty { next = ClipboardRules.setMode(next, toCopy, to: .copy, at: stamp) }
        if !toMove.isEmpty { next = ClipboardRules.setMode(next, toMove, to: .cut, at: stamp) }
        return next
    }
}
