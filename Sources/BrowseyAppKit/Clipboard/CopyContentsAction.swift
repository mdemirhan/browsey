import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// Copy Contents for one tab: puts a file's image or text on the system's clipboard, to paste in another app. It asks
/// first for a file that usually holds a password or a key, says when a slow disk holds it up, and the copy asked for
/// last, in any tab, is the one that lands; nothing lands over what was copied anywhere else while it was read.
@MainActor
final class CopyContentsAction {
    /// The system's clipboard (the one Paste as File reads).
    var pasteboard: () -> NSPasteboard
    var window: () -> NSWindow?
    var toasts: () -> ToastCenter?
    var notices: any ActionNoticePresenting = InWindowNoticePresenter()
    var confirm: @MainActor (_ question: WriteQuestion, _ window: NSWindow?) async -> Bool = { question, window in
        await WriteDialogs.drawQuestion(question, window)
    }
    var read: (_ path: String, _ guess: CopyContentsGuess) async -> Result<FileContents, FileContents.Failure> = {
        await FileContents.read($0, guess: $1)
    }
    /// Where a link at `path` leads, or `path` itself: found off the main thread and out of Swift's shared pool, as it
    /// asks the disk.
    var resolve: (_ path: String) async -> String = { path in
        await BlockingWork.run { DiskPath(path).asOnDisk().string }
    }
    /// An alias's original, or the path itself when it isn't an alias; nil for an alias whose original can't be found.
    var aliasOriginal: (_ path: String) async -> String? = { path in
        await Links.originalsOfAliases([path]).first ?? path
    }
    /// How long a read runs before "Copying…" is shown.
    var slowDelay: Duration = .milliseconds(500)

    /// The copies asked for onto each clipboard, by its name, from every tab and window: one that finds a later one
    /// asked for drops what it read, so the copy asked for last lands whichever is read first.
    private static var asked: [NSPasteboard.Name: Int] = [:]
    /// The tab whose "Copying…" shows, for each clipboard: a copy asked for in another tab ends it, as one asked for
    /// in the same tab does, since what it reads won't land.
    private static var copyingIn: [NSPasteboard.Name: WeakCopier] = [:]
    /// The "Copying…" toast shown, and which copy it is for.
    private var copyingToast: (copy: Int, id: String)?

    private final class WeakCopier {
        weak var copier: CopyContentsAction?
        init(_ copier: CopyContentsAction) { self.copier = copier }
    }

    init(
        pasteboard: @escaping () -> NSPasteboard, window: @escaping () -> NSWindow?,
        toasts: @escaping () -> ToastCenter?
    ) {
        self.pasteboard = pasteboard
        self.window = window
        self.toasts = toasts
    }

    static func secretQuestion(_ name: String) -> WriteQuestion {
        WriteQuestion(
            title: CopyContents.secretTitle(name), message: CopyContents.secretMessage,
            confirmLabel: CopyContents.secretConfirmLabel, destructive: false, cancelIsDefault: true)
    }

    /// Copies the file at `path`; true once it is on the clipboard. `announce` off leaves out the toast that says so,
    /// for the Info panel, whose button says "Copied" instead.
    @discardableResult
    func copy(_ shownPath: String, announce: Bool = true) async -> Bool {
        let board = pasteboard().name
        let mine = (Self.asked[board] ?? 0) + 1
        Self.asked[board] = mine
        let isLatest = { Self.asked[board] == mine }
        // What the copy before reads won't land, in this tab or another: its "Copying…" ends now, whatever this one
        // finds (an alias whose original is gone, a question).
        Self.copyingIn[board]?.copier?.endCopyingToast()
        endCopyingToast()
        // What was copied last when this was asked: anything copied since, here or in another app, isn't written over.
        let copiedAt = pasteboard().changeCount
        let name = NodePath.basename(shownPath)
        // An alias copies what its original holds, as a symbolic link does.
        guard let path = await aliasOriginal(shownPath) else {
            guard isLatest() else { return false }
            notices.show(
                title: "The Original Can\u{2019}t Be Found",
                message: MainWindowController.originalMissingMessage(shownPath), in: window())
            return false
        }
        guard isLatest() else { return false }
        let guess = CopyContents.guess(forName: NodePath.basename(path))
        // A link copies what it points to, so it is asked about for its own name or for that file's.
        var concealed = CopyContents.looksSecret(path: path)
        if !concealed, guess != .image {
            let target = await resolve(path)
            guard isLatest() else { return false }
            concealed = target != path && CopyContents.looksSecret(path: target)
        }
        let slow = Task { @MainActor [weak self, slowDelay] in
            try? await Task.sleep(for: slowDelay)
            guard !Task.isCancelled, let self, isLatest(),
                let id = self.toasts()?.push(.info, title: CopyContents.copyingTitle, message: name)
            else { return }
            self.copyingToast = (mine, id)
            Self.copyingIn[board] = WeakCopier(self)
        }
        let result = await read(path, guess)
        slow.cancel()
        endCopyingToast(of: mine)
        // A later copy took over, in this tab or another: what it reads is what lands.
        guard isLatest() else { return false }
        // Something else was copied while it was read: that stays, and nothing is said, as for a later copy.
        guard pasteboard().changeCount == copiedAt else { return false }
        // Asked once the file is read, and only of text, the only kind copied as a secret: a Keynote document
        // (".key") or a picture named like a key is copied without a question.
        if concealed, case .success(let contents) = result, contents.kind == .text {
            guard await confirm(Self.secretQuestion(name), window()), isLatest() else { return false }
        }
        switch result {
        case .success(let contents):
            // Only text is marked as private: an image found in a file named like a key is no secret.
            guard contents.write(to: pasteboard(), concealed: concealed && contents.kind == .text) else {
                notices.show(
                    title: CopyContents.failureTitle(contents.kind), message: CopyContents.pasteboardMessage,
                    in: window())
                return false
            }
            if announce { toasts()?.push(.success, title: CopyContents.copiedTitle(contents.kind), message: name) }
            return true
        case .failure(let failure):
            report(failure, name: name, guess: guess)
            return false
        }
    }

    /// Ends the "Copying…" toast: whichever copy's it is, or only copy `copy`'s.
    private func endCopyingToast(of copy: Int? = nil) {
        guard let shown = copyingToast, copy == nil || shown.copy == copy else { return }
        toasts()?.dismiss(shown.id)
        copyingToast = nil
    }

    /// What can't be copied by its nature is said in a toast; what went wrong reading it, in an alert.
    private func report(_ failure: FileContents.Failure, name: String, guess: CopyContentsGuess) {
        let title = CopyContents.failureTitle(guess.kind)
        switch failure {
        case .tooLarge(let kind):
            toasts()?.push(.info, title: CopyContents.tooLargeTitle, message: CopyContents.tooLargeMessage(kind))
        case .empty:
            toasts()?.push(.info, title: CopyContents.emptyTitle, message: name)
        case .notImageOrText:
            toasts()?.push(.info, title: CopyContents.notImageOrTextTitle, message: name)
        case .notAnImage:
            notices.show(title: title, message: CopyContents.notAnImageMessage, in: window())
        case .unknownEncoding:
            notices.show(title: title, message: CopyContents.unknownEncodingMessage, in: window())
        case .unreadable(let reason):
            notices.show(title: title, message: CopyContents.unreadableMessage(name, reason), in: window())
        }
    }
}
