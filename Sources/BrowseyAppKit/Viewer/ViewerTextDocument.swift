// The text a viewer shows as a document: Read or Edit, its edits and whether they are saved, its saves off the main
// thread, the questions before edits are left, the bar that tells of the file on disk changing under them, and Revert
import AppKit
import BrowseyFoundation
import Foundation

/// What a viewer's text document asks of the viewer that shows it.
@MainActor
protocol ViewerTextDocumentHost: AnyObject {
    /// Which file shown this is: work begun for one file checks, as it resumes, that the file is still the one shown.
    var showingNumber: Int { get }
    var isText: Bool { get }
    var fileName: String? { get }
    /// The text's changes, typed or read again: a save notes them as it begins, and an edit since is one it doesn't
    /// write.
    var changes: Int { get }
    /// How the text is written to its file: its encoding and its line endings.
    var textFormat: TextFormat { get }
    /// The window the questions and alerts about the edits are asked in.
    var documentWindow: NSWindow? { get }
    var timers: any TimerScheduling { get }
    var readFile: @Sendable (DiskPath) async -> ViewerFile { get }
    /// Whether the window refuses to write the file at `path`, and says why (`ViewerController.refusesPath`).
    func refusesWriting(_ path: DiskPath) -> Bool
    func refreshChrome()
    /// `bar`, made now, over the text with the viewer's other bars, hidden until it is shown.
    func placeBar(_ bar: NSView)
    /// A bar over the text showed or hid: the viewer is laid out again.
    func barsChanged()
    /// `text`, as the file has it, in place of the edits, the place in it kept.
    func showSavedText(_ text: String)
    /// The file's text was read again: `format` is how it is written now.
    func textFormatRead(_ format: TextFormat)
    /// The Preview, where it shows, made again from the text as it is now.
    func drawPreviewAgain()
    /// The file went, as `how` says: the viewer says so in place of the text.
    func showGone(_ how: ViewerController.GoneFile)
}

/// The text shown as a document, the only part of the viewer that writes files: Read or Edit, the edits measured
/// against the file as it was read or last saved, a save written off the main thread one at a time, the question
/// asked before edits are left, the bar that tells of the file changing or going on disk while edited, and Revert.
/// Work that crosses an `await` checks as it resumes that the file it began for is still the one shown
/// (`ViewerTextDocumentHost.showingNumber`); where the file is and whether it went is the tracking's
/// (`ViewerFileTracking`), which a save tells what it wrote.
@MainActor
final class ViewerTextDocument {
    weak var host: ViewerTextDocumentHost?
    private let textView: ViewerTextView
    private let tracking: ViewerFileTracking

    init(textView: ViewerTextView, tracking: ViewerFileTracking) {
        self.textView = textView
        self.tracking = tracking
    }

    /// Edit, not Read: the text takes typing.
    private(set) var isEditing = false
    /// The text differs from the file, or a save of it is under way: whatever would leave the file asks about it
    /// (`confirmLeave`), which waits for the save first.
    private(set) var isDirty = false
    /// The text as the file has it: Undo back to it leaves nothing to save.
    private var savedText: NSString = "" {
        didSet { textBase += 1 }
    }
    /// Counts what the edits are measured against changing: the text read or saved (`savedText`), or edits let go. A
    /// save that finds it changed since it began leaves the edits as they are (`saveEnded`).
    private var textBase = 0
    /// The date of the version of the file the text was read or saved as: Save doesn't replace another written since.
    private(set) var knownModified: Date?
    /// How the text is written over its file, off the main thread (`BlockingWork`): `ViewerFile.save` (the text, its
    /// format, the path, whether a file that went is put back, and the date of the version the edits were made to),
    /// or a test's, which holds it as a disk that stopped answering would, or fails.
    var writeFile: @Sendable (String, TextFormat, DiskPath, Bool, Date?) throws -> ViewerFile.Written = {
        try ViewerFile.save($0, as: $1, to: $2, puttingBack: $3, expected: $4)
    }
    /// How long a save runs before the bar says "Saving…": a save that ends sooner changes nothing on screen but the
    /// edits it saved.
    var slowSaveDelay: Duration = .milliseconds(500)
    /// The save under way, one at a time (`startSave`).
    private var saving: Saving?
    /// Counts the saves begun: one let go of (another file shown) is told from the one under way.
    private(set) var savesBegun = 0
    /// The bar that says the file changed on disk or went while edited, made the first time it is needed.
    private(set) var conflictBarIfMade: ViewerConflictBar?

    private var conflictBar: ViewerConflictBar {
        if let made = conflictBarIfMade { return made }
        let made = ViewerConflictBar()
        made.isHidden = true
        made.onKeepMine = { [weak self] in self?.keepMine() }
        made.onUseDisk = { [weak self] in self?.useFileOnDisk() }
        conflictBarIfMade = made
        host?.placeBar(made)
        return made
    }

    /// Edit, or Read: the text takes typing or not.
    func setEditing(_ editing: Bool) {
        isEditing = editing
        textView.isEditable = editing
    }

    /// A file was read, of any kind: its date is the version a save of text over it expects.
    func fileRead(modified: Date?) {
        knownModified = modified
    }

    /// The text read is the file's, which the edits are measured against.
    func textRead(_ text: String) {
        savedText = text as NSString
    }

    /// The viewer is put away: no text, and no version known.
    func putAway() {
        savedText = ""
        knownModified = nil
    }

    /// The bar over the text says `kind`.
    func showConflict(_ kind: ViewerConflictBar.Kind) {
        conflictBar.show(kind)
        host?.barsChanged()
    }

    /// Another version of the file is on disk, dated `modified`, under the edits: it is the version Save replaces, and
    /// the bar says so.
    func otherVersionOnDisk(modified: Date?) {
        knownModified = modified
        showConflict(.changed)
    }

    /// The file shown is let go, its edits asked about before: they go, and it is in Read.
    func letGoOfEdits() {
        isDirty = false
        isEditing = false
        textView.isEditable = false
    }

    /// The text changed, typed or put in place: whether it has edits, and whether Save would write any, follow.
    /// `couldSave`: whether Save would have before.
    func textChanged(couldSave: Bool) {
        // While a save runs the file isn't as the text is yet, whatever is typed: leaving waits for it.
        let dirty = saving != nil || textDiffersFromFile
        if dirty != isDirty || canSave != couldSave {
            isDirty = dirty
            host?.refreshChrome()
        }
    }

    /// The text differs from the file as it was read or last saved.
    private var textDiffersFromFile: Bool {
        let text = (textView.textStorage?.string ?? "") as NSString
        return text.length != savedText.length || !text.isEqual(to: savedText as String)
    }

    // MARK: Saving

    /// Save, from the bar, its menu or the key: writes the text over the file, off the main thread (`startSave`). Asked
    /// for while a save runs, it saves once that one ends, if there are edits made meanwhile; otherwise it does
    /// nothing. A file that went while shown is never written back unasked: the question says so, and Save there puts
    /// it back where it was.
    func save() {
        guard let gone = tracking.gone, saving == nil else {
            startSave()
            return
        }
        guard let host, host.isText, let window = host.documentWindow else { return }
        let title = ViewerController.goneTitle(gone, host.fileName ?? "")
        let number = host.showingNumber
        Task { [weak self] in
            let answer = await InWindowAlerts.ask(
                title: title,
                message: "Save makes a new file where it was, with your changes."
                    + (gone == .trashed ? " The one in the Trash stays there." : ""),
                buttons: [
                    AlertButtonSpec("Cancel", .plain, answer: false),
                    AlertButtonSpec("Save", .default, answer: true),
                ], escape: false, in: window)
            guard answer, let self, let host = self.host, number == host.showingNumber, self.tracking.gone != nil
            else { return }
            self.startSave(puttingBack: true)
        }
    }

    /// Saves the text as it is now and waits for it, after the save under way: true once the file has the text.
    /// `puttingBack`: a file that went is put back where it was, as whatever asked said it would be.
    func saveAndWait(puttingBack: Bool = false) async -> Bool {
        guard startSave(puttingBack: puttingBack) else { return false }
        return await savesEnded() == .written
    }

    /// A save under way: written off the main thread, as a disk may not answer for long (a share that stopped), so
    /// nothing else waits for it but what would leave the file.
    private struct Saving {
        /// Which save this is (`savesBegun`).
        let number: Int
        /// The text's `changes` as it began: a change since is an edit it doesn't write.
        let changes: Int
        /// Where the file was as it began, which it writes.
        let startedAt: DiskPath
        /// The file it writes, where Browsey moved it since (`saveTargetMoved`): written before it was moved, the file
        /// the viewer shows is the one with the text.
        var path: DiskPath
        /// It ran long enough for the bar to say "Saving…".
        var shown = false
        /// Save was asked for again meanwhile, for edits made since: once this one ends, the text is saved again.
        var again = false
        /// What it ends with, which leaving waits for (`savesEnded`).
        let task: Task<SaveEnd, Never>
        /// Says "Saving…" once `slowSaveDelay` has gone by.
        let slow: Task<Void, Never>
    }

    enum SaveEnd: Equatable, Sendable {
        /// The file has the text it began with.
        case written
        /// It couldn't be written, which an alert says: the edits stay.
        case failed
        /// Written or not, it is no longer the text shown's: another file shows, or what the edits are measured against
        /// changed meanwhile (the file read again, the edits let go, the file moved). The edits stay as they are.
        case letGo
    }

    var isSaving: Bool { saving != nil }

    /// A save has run long enough for the bar to say "Saving…".
    var savingShown: Bool { saving?.shown == true }

    /// Save would write what isn't written yet: edits, none of them being saved already or asked to be after it.
    var canSave: Bool {
        guard isDirty else { return false }
        guard let saving else { return true }
        return !saving.again && saving.changes != host?.changes
    }

    /// Writes the text as it is now over the file, or where the file was if it went, off the main thread. One at a
    /// time: asked for while one runs, the text is saved again once it ends, if it was changed since it began. The
    /// edits count as unsaved while it runs, so whatever would leave the file waits for it (`confirmLeave`), and the
    /// file's watch is held back meanwhile, the disk looked at once it ends: the app's own write is never taken for
    /// another app's. A failure says why and keeps the edits.
    /// False when there is nothing to save, a file with no text; true when a save began, or one under way is to save
    /// what is asked.
    /// `shown`: the bar says "Saving…" from the start, for a save that follows one that said so. `puttingBack`: a
    /// file known to have gone is put back where it was, as the person was asked; otherwise one not where it was
    /// isn't written anew (`ViewerFile.write`).
    @discardableResult
    private func startSave(shown: Bool = false, puttingBack: Bool = false) -> Bool {
        // Every save comes here (Save, "Save changes?", one queued after another): a file whose path a row of a name
        // that can't be read shares is never written.
        guard let host, let path = tracking.filePath, host.isText, !host.refusesWriting(path) else { return false }
        if saving != nil {
            if canSave {
                saving?.again = true
                host.refreshChrome()
            }
            return true
        }
        // A copy of the text and of how many changes made it: what is typed meanwhile stays an edit.
        let text = textView.string
        let format = host.textFormat
        let base = textBase
        let name = host.fileName ?? ""
        let write = writeFile
        // Put back where it was only once it was known to have gone, and asked for (`save`, `confirmLeave`).
        let puttingBack = puttingBack && tracking.gone != nil
        // The version the edits were made to: another written since, unseen (on a share), isn't replaced.
        let expected = knownModified
        savesBegun += 1
        let number = savesBegun
        // A look at the disk begun before isn't taken: the save's own write would answer it. One is taken after.
        tracking.setAsideChecksBegun()
        let task = Task { [weak self] () -> SaveEnd in
            let outcome = await BlockingWork.run { () -> Result<ViewerFile.Written, any Error> in
                Result { try write(text, format, path, puttingBack, expected) }
            }
            guard let self else {
                if case .success = outcome { return .written }
                return .failed
            }
            return self.saveEnded(outcome, number: number, text: text, base: base, name: name)
        }
        let delay = slowSaveDelay
        let timers = host.timers
        let slow = Task { [weak self] in
            guard await timers.sleep(for: delay), let self, self.saving?.number == number else { return }
            self.saving?.shown = true
            self.host?.refreshChrome()
        }
        saving = Saving(
            number: number, changes: host.changes, startedAt: path, path: path, shown: shown, task: task, slow: slow)
        if !isDirty {
            isDirty = true
            host.refreshChrome()
        }
        return true
    }

    /// The save `number` ended with `outcome`, of `text`, begun with the edits measured against `base`.
    private func saveEnded(
        _ outcome: Result<ViewerFile.Written, any Error>, number: Int, text: String, base: Int, name: String
    ) -> SaveEnd {
        guard let ended = saving, ended.number == number else {
            // Let go of as another file showed: it says only that it failed.
            guard case .failure(let error) = outcome else { return .letGo }
            tellSaveFailed(name, error)
            return .failed
        }
        ended.slow.cancel()
        saving = nil
        // Still the text it began from, and the file it wrote: where Browsey moved it since (`saveTargetMoved`).
        // Written where it was, the file went before it was replaced, and the write said so.
        let same = base == textBase && tracking.filePath.map { $0 == ended.path } == true
        let end: SaveEnd
        switch outcome {
        case .success(let written) where same:
            knownModified = written.modified
            savedText = NSString(string: text)
            // What is written is the file from now on: put in place of the one there, or back where one was. Moved by
            // Browsey since, it was known again where it went (`follow`), which a disk without file ids knows only by
            // its path: the identity the write took where it was isn't that, nor, renamed before the write replaced it
            // (a change of letter case on a disk that ignores it), the one taken then. It is taken again where the file
            // is now, by the look at the disk after the save.
            tracking.written(identity: (ended.startedAt == ended.path) ? written.identity : nil)
            conflictBarIfMade?.isHidden = true
            end = .written
        case .success:
            end = .letGo
        case .failure(let error):
            // Named as the bar names it now: Browsey may have renamed it meanwhile.
            tellSaveFailed(host?.fileName ?? name, error)
            end = .failed
        }
        // What was typed during the save stays an edit.
        isDirty = textDiffersFromFile
        // Save asked for again meanwhile: the edits made since are saved now, the bar still saying so if it did. Not
        // after a failure, which said so. The disk is looked at once that one ends, or now where it doesn't begin (the
        // window refuses the file).
        let savesAgain = ended.again && end == .written && isDirty && startSave(shown: ended.shown)
        // Otherwise the disk looked at now, against what was written: what the watch told of meanwhile was held back
        // for this.
        if !savesAgain { tracking.changedOnDisk() }
        host?.refreshChrome()
        return end
    }

    /// The file a save under way writes was moved or renamed by Browsey from `old` to `new`: written before the move,
    /// it is this file, so the save writes `new` from now on.
    func saveTargetMoved(from old: DiskPath, to new: DiskPath) {
        if let writing = saving?.path, writing == old { saving?.path = new }
    }

    /// The save under way is no longer the text shown's (another file shows): it goes on to its end on its own, as a
    /// write once begun can't be called back, and says only that it failed.
    func letGoOfSave() {
        saving?.slow.cancel()
        saving = nil
    }

    /// Waits for the save under way and any asked for after it: how the last ended, `.written` with none.
    private func savesEnded() async -> SaveEnd {
        var end = SaveEnd.written
        while let saving { end = await saving.task.value }
        return end
    }

    private func tellSaveFailed(_ name: String, _ error: any Error) {
        guard let window = host?.documentWindow else { return }
        InWindowAlerts.notice(
            title: "Couldn’t Save “\(name)”", message: error.localizedDescription, in: window)
    }

    // MARK: Leaving the edits

    private enum LeaveAnswer: Equatable, Sendable { case save, discard, cancel }

    /// The questions about edits open in each window, by the window: what they asked counts until each is answered.
    /// One window's, whichever of its panes' viewers asks: two panes asking at once would put a second question over
    /// the first, which a click meant for the first might answer.
    private static var leaveQuestionsOpen: [ObjectIdentifier: Int] = [:]

    /// Whether the file may be left: true at once without edits; with edits, after Save or Don't Save. A save under way
    /// is waited for first: it may leave nothing to ask about, and one that fails keeps the file on screen, its alert
    /// saying why. Edits typed while the question's own Save ran are asked about in turn: the text left on screen is
    /// never let go unasked. Asked once at a time in a window: what asks while a question is on screen (a second click,
    /// a key held, the other pane's file) is answered as Cancel, the first question's answer standing for what it was
    /// asked for, and the other file staying on screen with its edits. Once it is gone from the screen another may be
    /// asked, though the first's answer hasn't reached its asker yet.
    func confirmLeave() async -> Bool {
        while true {
            if saving != nil, await savesEnded() == .failed { return false }
            guard isDirty, let window = host?.documentWindow else { return true }
            // What the question says: a file that went is put back only where it said so, and the version on disk
            // when it was asked is the one Save may replace.
            let wasGone = tracking.gone != nil
            let versionAsked = knownModified
            guard let answer = await askToLeave(in: window) else { return false }
            switch answer {
            case .save:
                // Gone while the question was open: asked again, saying so, before it is put back.
                if tracking.gone != nil, !wasGone { continue }
                // There again, or written by another app meanwhile: the answer was about another version than the one
                // on disk now. The file stays, with the bar that offers the edits or the file on disk.
                let cameBack = wasGone && tracking.gone == nil
                let rewritten = !wasGone && knownModified != versionAsked
                if cameBack || rewritten { return false }
                guard await saveAndWait(puttingBack: wasGone) else { return false }
            case .discard:
                discardEdits()
                return true
            case .cancel: return false
            }
        }
    }

    /// Save, Don't Save or Cancel, asked of the edits; nil while the question asked before is still on screen.
    private func askToLeave(in window: NSWindow) async -> LeaveAnswer? {
        let id = ObjectIdentifier(window)
        if Self.leaveQuestionsOpen[id, default: 0] > 0, DialogScrim.front(in: window) != nil { return nil }
        Self.leaveQuestionsOpen[id, default: 0] += 1
        defer {
            let left = Self.leaveQuestionsOpen[id, default: 1] - 1
            Self.leaveQuestionsOpen[id] = left > 0 ? left : nil
        }
        // A file that went says so: Save puts it back where it was.
        let name = host?.fileName ?? ""
        let title = tracking.gone.map { ViewerController.goneTitle($0, name) + " Save your changes where it was?" }
        return await InWindowAlerts.ask(
            title: title ?? "Save changes to “\(name)”?",
            message: "Your changes will be lost if you don’t save them.",
            buttons: [
                AlertButtonSpec("Don’t Save", .plain, answer: LeaveAnswer.discard),
                AlertButtonSpec("Cancel", .plain, answer: LeaveAnswer.cancel),
                AlertButtonSpec("Save", .default, answer: LeaveAnswer.save),
            ], escape: .cancel, in: window)
    }

    /// Don't Save: the edits go.
    private func discardEdits() {
        // The edits go, the text back as the file has it, its place kept: a viewer that stays on screen after
        // all (a folder that couldn't be opened) never shows edits let go as if they were saved.
        host?.showSavedText(savedText as String)
        host?.drawPreviewAgain()
        textBase += 1
        isDirty = false
        host?.refreshChrome()
    }

    // MARK: The file on disk in place of the edits

    /// The file as it is on disk in place of the edits, as one change Undo takes back. Asked for while a save runs, it
    /// goes back to the file as the save leaves it, once it ends.
    func revertToSaved() {
        guard isDirty, let host else { return }
        if saving != nil {
            let number = host.showingNumber
            Task { [weak self] in
                // Held weakly while waiting: a save on a disk that stopped answering may take long.
                while let pending = self?.saving?.task { _ = await pending.value }
                guard let self, let host = self.host, number == host.showingNumber else { return }
                self.revertToSaved()
            }
            return
        }
        guard let gone = tracking.gone else {
            useFileOnDisk()
            return
        }
        // Nothing on disk to go back to: the edits go, and the viewer says the file went.
        isDirty = false
        conflictBarIfMade?.isHidden = true
        host.showGone(gone)
        host.refreshChrome()
    }

    /// The bar over the text hidden: the edits are kept as they are.
    func keepMine() {
        conflictBarIfMade?.isHidden = true
        host?.barsChanged()
    }

    /// The file's text in place of the edits, as one change Undo takes back, in Read as in Edit: as a save under way
    /// leaves it, once it ends. The Preview, shown, is drawn again from it.
    private func useFileOnDisk() {
        guard let host else { return }
        conflictBarIfMade?.isHidden = true
        host.barsChanged()
        let number = host.showingNumber
        let readFile = host.readFile
        Task { [weak self] in
            // Held weakly while waiting: a save on a disk that stopped answering may take long.
            while let pending = self?.saving?.task { _ = await pending.value }
            guard let path = self?.tracking.filePath, number == self?.host?.showingNumber, let saves = self?.savesBegun
            else { return }
            let file = await readFile(path)
            guard let self, let host = self.host, number == host.showingNumber,
                case .text(let text, let format, _, _) = file.content
            else {
                return
            }
            // A save begun during the read, under way or ended, wrote the edits over what was read: the file is read
            // again after it.
            guard saves == self.savesBegun else { return self.useFileOnDisk() }
            host.textFormatRead(format)
            self.knownModified = file.modified
            self.savedText = NSString(string: text)
            self.replaceWholeText(with: text)
            self.isDirty = self.textDiffersFromFile
            host.drawPreviewAgain()
            host.refreshChrome()
        }
    }

    /// `text` in place of the whole text, as typing would put it there: one change Undo takes back, the line numbers,
    /// the colors and the edits told of as for one typed. The view refuses a change while it can't be edited, so in
    /// Read it is let take this one alone.
    private func replaceWholeText(with text: String) {
        let editable = textView.isEditable
        textView.isEditable = true
        defer { textView.isEditable = editable }
        let whole = NSRange(location: 0, length: (textView.string as NSString).length)
        guard textView.shouldChangeText(in: whole, replacementString: text) else { return }
        textView.replaceCharacters(in: whole, with: text)
        textView.didChangeText()
    }
}
