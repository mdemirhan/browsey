import AVFoundation
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import PDFKit
import UniformTypeIdentifiers

/// A file as the viewer reads it. Unchecked for its PDF, which is made off the main actor and only read
/// on it.
struct ViewerFile: @unchecked Sendable {
    enum Content: Sendable {
        case text(String, TextFormat, TextLanguage, Indentation?)
        /// Not text: Quick Look shows it.
        case other
        /// What the viewer doesn't show the content of (`ViewerContent`): a card for it, with one button.
        case card(ViewerCard)
        case folder
        /// Text, but more than the viewer reads.
        case tooLarge(Int64)
        case unreadable(String)
    }

    /// Where the file is: where it was read, and where it was found since if it was moved or renamed.
    var path: DiskPath
    let content: Content
    let modified: Date?
    let size: Int64
    /// A picture, which the viewer reads itself off the main thread (`ViewerPictures`), a RAW's embedded JPEG first.
    var isPicture = false
    /// A PDF's pages, read with the file; none for one locked with a password, which Quick Look shows and asks for.
    var pdf: PDFDocument?
    /// A movie or a sound, which the viewer plays itself where the system can play it.
    var mayPlay = false
    var plays = false
    /// A presentation, whose pages are slides.
    var isPresentation = false
    /// The file as what it is, to find it again where it is moved or renamed; nil for one that can't be read.
    var identity: ViewerFileIdentity?
    /// Whether anything was at the path as it was read: not for a file moved, renamed or deleted before the read.
    var wasThere = true
    /// What a card says of the file, read with it.
    var cardFacts: ViewerCardFacts?
    /// Where each line of its text starts (`SyntaxColoring.lineStarts`), worked out with the read, off the main thread:
    /// set only with the text, which can't change after.
    private(set) var lineStarts: [Int]?

    /// A file up to this size is shown and can be edited.
    static let viewLimit: Int64 = 50 * 1024 * 1024

    /// What Quick Look shows better than text: pictures, movies, sound, PDFs, fonts, archives, apps, documents. RTF is
    /// text to the system, but its text is markup: Quick Look shows it as the document it is.
    private static let previewTypes: [UTType] = [
        .image, .audiovisualContent, .pdf, .font, .archive, .diskImage, .application, .bundle, .presentation,
        .spreadsheet, .executable, .rtf,
    ]

    /// Reads `path`, off the main actor and out of Swift's shared threads, in the Viewer's own few places
    /// (`BlockingWork.runForViewerUnlessCancelled`): a disk that stops answering holds those reads, not the app's
    /// other work, however many files are stepped onto meanwhile, and a share holds only its own few of them, not the
    /// reads of other disks. Nil when the task is cancelled (the file stepped past) before the read begins.
    /// `mounts`: the mounted disks, `MountTable.list()`, or a test's. `reading`: the read itself, `readNow`; a test's
    /// holds it as such a disk would.
    static func read(
        _ path: DiskPath, mounts: [Mount]? = nil,
        reading: @escaping @Sendable (DiskPath) -> ViewerFile = ViewerFile.readNow
    ) async -> ViewerFile? {
        // The share the file is on, from the system's table (no disk is asked), by the path as it is spelled: a file
        // on this Mac's own disks, or through a link on one into a share, takes any place.
        let share = MountTable.mount(holding: path, in: mounts ?? MountTable.list()).flatMap {
            $0.isLocal ? nil : $0.path
        }
        guard var file = await BlockingWork.runForViewerUnlessCancelled(on: share, { reading(path) }) else {
            return nil
        }
        if file.mayPlay {
            // A kind the system can't play (an AVI, an MKV) is Quick Look's.
            let asset = AVURLAsset(url: file.path.url(isDirectory: false))
            file.plays = (try? await asset.load(.isPlayable)) == true
        }
        return file
    }

    /// A symbolic link or an alias is read as its original, which its `path` is then: what is saved goes there, not
    /// over the link.
    static func readNow(_ shownPath: DiskPath) -> ViewerFile {
        guard let path = Links.original(of: shownPath) else {
            var missing = ViewerFile(
                path: shownPath,
                content: .unreadable(
                    "The original of \u{201C}\(shownPath.name)\u{201D} can\u{2019}t be found."),
                modified: nil, size: 0)
            // A Finder alias whose original went is there itself; a file, or a symbolic link whose original went, isn't.
            missing.wasThere = access(shownPath.string, F_OK) == 0
            return missing
        }
        let url = path.url(isDirectory: false)
        let values = try? url.resourceValues(forKeys: [
            .isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .contentTypeKey,
        ])
        let modified = values?.contentModificationDate
        let size = Int64(values?.fileSize ?? 0)
        let identity = values == nil ? nil : ViewerFileIdentity(path: path)
        func file(_ content: Content) -> ViewerFile {
            ViewerFile(path: path, content: content, modified: modified, size: size, identity: identity)
        }
        guard let values else {
            var unread = file(.unreadable("The file can’t be read."))
            unread.wasThere = access(path.string, F_OK) == 0
            return unread
        }
        let isPackage = values.isDirectory == true && values.isPackage == true
        if values.isDirectory == true, !isPackage {
            // The Viewer view shows a folder selected as a card.
            var folder = file(.folder)
            folder.cardFacts = ViewerCardFacts.read(.folder, shownPath: shownPath, original: path, size: nil)
            return folder
        }
        func card(_ kind: ViewerCard) -> ViewerFile {
            var made = file(.card(kind))
            made.cardFacts = ViewerCardFacts.read(kind, shownPath: shownPath, original: path, size: values.fileSize)
            return made
        }
        // A link or an alias whose original isn't shown is a card of its own, which shows the original.
        let isLink =
            (try? shownPath.url(isDirectory: false).resourceValues(forKeys: [.isSymbolicLinkKey]))?
            .isSymbolicLink == true || Links.isFinderAlias(shownPath)
        let verdict = ViewerContent.of(name: path.name, isPackage: isPackage)
        if case .card(let kind) = verdict { return card(isLink ? .link : kind) }
        if isPackage { return file(.other) }
        // A name the viewer knows is read as text, whatever the system takes it for: `.ts` is a video to it.
        let named = TextLanguage.detect(fileName: path.name) != .plainText
        // A file with no extension, of a kind that holds nothing to show (a program, an archive or a bundle named so),
        // is a card, as the rule says of what isn't text: not Quick Look's icon. One with an extension the rule doesn't
        // know stays Quick Look's, which may draw it.
        if verdict == .showsIfText, path.ext.isEmpty, let type = values.contentType,
            [UTType.executable, .archive, .application, .bundle, .diskImage].contains(where: { type.conforms(to: $0) })
        {
            return card(isLink ? .link : .other)
        }
        if !named, let type = values.contentType, !type.conforms(to: .text) || type.conforms(to: .rtf),
            previewTypes.contains(where: { type.conforms(to: $0) })
        {
            var picture = file(.other)
            picture.isPresentation = type.conforms(to: .presentation)
            if type.conforms(to: .image) {
                picture.isPicture = true
            } else if type.conforms(to: .pdf), let pdf = PDFDocument(url: url), !pdf.isLocked, pdf.pageCount > 0 {
                picture.pdf = pdf
            } else if type.conforms(to: .audiovisualContent) {
                picture.mayPlay = true
            }
            return picture
        }
        if size > viewLimit {
            let prefix = (try? FileHandle(forReadingFrom: url))
                .flatMap { handle in
                    defer { try? handle.close() }
                    return try? handle.read(upToCount: TextDecoding.sniffLength)
                }
            if prefix.map(TextDecoding.looksLikeText) == true { return file(.tooLarge(size)) }
            return verdict == .showsIfText ? card(isLink ? .link : .other) : file(.other)
        }
        let data: Data
        do {
            data = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            return file(.unreadable("The file can’t be read. \(error.localizedDescription)"))
        }
        // A file of a kind the rule doesn't know is shown only when it holds text.
        guard let (text, format) = TextDecoding.decode(data) else {
            return verdict == .showsIfText ? card(isLink ? .link : .other) : file(.other)
        }
        let firstLine = text.prefix(200).split(separator: "\n", maxSplits: 1).first.map(String.init)
        let language = TextLanguage.detect(fileName: path.name, firstLine: firstLine)
        var shown = file(.text(text, format, language, TextDecoding.indentation(of: text)))
        shown.lineStarts = SyntaxColoring.lineStarts(ofUTF8: text)
        return shown
    }

    /// Writes `text` over the file at `path` as `format` says. The file is written beside its original and then put in
    /// its place, which keeps the original's permissions, tags and dates as the system's replace does; a link is
    /// followed to the file it names. `puttingBack`: the file is known to have gone (to the Trash, or deleted), and
    /// asked to be put back where it was; otherwise one no longer there isn't written anew, as it went while it was
    /// being saved (moved, renamed or deleted) and wherever it is now hasn't the text. `expected`: the date of the
    /// version the edits were made to, as the viewer last read or wrote it, or as the person was shown it changed:
    /// a file of another date (written by another Mac on a share, which no watch tells of) isn't replaced, nor is
    /// anything at the path of a file put back. Nil when it isn't known.
    static func write(
        _ text: String, as format: TextFormat, to path: DiskPath, puttingBack: Bool, expected: Date? = nil
    ) throws -> Date? {
        guard let data = TextDecoding.encode(text, as: format) else {
            throw ViewerSaveError.encoding(format.encodingName)
        }
        // A link is followed to the file it names, as the disk spells it.
        let url = path.asOnDisk().url(isDirectory: false)
        let manager = FileManager.default
        let folder = try manager.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        defer { try? manager.removeItem(at: folder) }
        let temporary = folder.appendingPathComponent(path.name)
        try data.write(to: temporary)
        // Looked at last, just before the write: what the disk has now.
        if puttingBack {
            // A file that went (to the Trash, or deleted) is put back where it was, where there is nothing: anything
            // there now (another file, a link, one that leads nowhere) is another's, never replaced.
            var info = stat()
            guard lstat(path.string, &info) != 0 else { throw ViewerSaveError.somethingThere }
            try manager.moveItem(at: temporary, to: url)
        } else if access(path.string, F_OK) == 0 {
            if let expected {
                // A date that can't be read isn't taken for the one expected.
                let now = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                guard now == expected else { throw ViewerSaveError.changedOnDisk }
            }
            _ = try manager.replaceItemAt(url, withItemAt: temporary)
        } else {
            throw ViewerSaveError.notThere
        }
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// What a save left on the disk: the file's date as written, and the file as what it is now, which the write put
    /// in place of the one there (or back where one was).
    struct Written: Sendable {
        var modified: Date?
        var identity: ViewerFileIdentity?
    }

    /// `write`, then the file's identity as it now is. Every step asks the disk, which may not answer for long (a share
    /// that stopped): the viewer runs it off the main thread (`BlockingWork`).
    static func save(
        _ text: String, as format: TextFormat, to path: DiskPath, puttingBack: Bool, expected: Date? = nil
    ) throws -> Written {
        SlowDiskForTrying.wait(before: path)
        let modified = try write(text, as: format, to: path, puttingBack: puttingBack, expected: expected)
        return Written(modified: modified, identity: ViewerFileIdentity(path: path))
    }
}

enum ViewerSaveError: LocalizedError, Equatable {
    case encoding(String)
    /// The file isn't where it was, to be written over: moved, renamed or deleted.
    case notThere
    /// The file was written since the version the edits were made to, by another app or another Mac.
    case changedOnDisk
    /// A file that had gone was to be put back, and another is in its place now.
    case somethingThere

    var errorDescription: String? {
        switch self {
        case .encoding(let name): "Some characters can’t be written in \(name), the file’s encoding."
        case .notThere: "It was moved, renamed or deleted. Your changes haven’t been saved."
        case .changedOnDisk: "It was changed since it was opened. Your changes haven’t been saved."
        case .somethingThere: "Another item is in its place now. Your changes haven’t been saved."
        }
    }
}

/// A file known by what it is rather than by its path, as a document app knows its file: moved or renamed on its
/// disk, by this app or another, it is found where it went. Not found once it is deleted or moved to another disk,
/// which makes another file of it. Held as a bookmark, which finds the file by its identity on the disk: a file
/// reference URL is the same, but Swift's `URL` turns one back into the path it had.
struct ViewerFileIdentity: Sendable {
    private let bookmark: Data

    init?(path: DiskPath) {
        guard let bookmark = try? path.url(isDirectory: false).bookmarkData(options: [.minimalBookmark])
        else { return nil }
        self.bookmark = bookmark
    }

    /// Where the file is now, as the disk spells it; nil once it is gone. Nothing is mounted or asked of the user to
    /// find it.
    var currentPath: DiskPath? {
        var stale = false
        guard
            let found = try? URL(
                resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale),
            let path = DiskPath(urlSpelling: found)
        else { return nil }
        let onDisk = path.asOnDisk()
        return access(onDisk.string, F_OK) == 0 ? onDisk : nil
    }
}

/// What a card says of a file (`ViewerCardView`), read with it, off the main actor: the icon the app draws for it,
/// its kind, size and date, the app its button opens it with, and the line its kind has. Unchecked for the icon, made
/// off the main actor and only drawn on it.
struct ViewerCardFacts: @unchecked Sendable {
    var card: ViewerCard
    var icon: NSImage?
    var kind: String?
    /// Nil for a package, whose size is that of everything in it, worked out only when asked (Calculate Size).
    var size: Int64?
    var modified: Date?
    /// The app the button opens it with: its default app, or for a web link the browser.
    var appName: String?
    /// An app's version, where a link leads, a web link's address.
    var extra: String?

    var buttonTitle: String { card.buttonTitle(appName: appName) }

    /// `shownPath`: the item shown, a link itself for a link; `original`: what it leads to, the item itself otherwise.
    static func read(_ card: ViewerCard, shownPath: DiskPath, original: DiskPath, size: Int?) -> ViewerCardFacts {
        let shown = shownPath.url(isDirectory: false)
        let values = try? shown.resourceValues(forKeys: [
            .contentModificationDateKey, .fileSizeKey, .isPackageKey,
        ])
        // A symbolic link has the chain on its original's icon, as the lists draw it (`LinkBadge`); macOS would draw
        // the arrow an alias has.
        var linkInfo = stat()
        let isSymlink =
            lstat(shownPath.string, &linkInfo) == 0 && linkInfo.st_mode & S_IFMT == S_IFLNK && original != shownPath
        let icon =
            isSymlink
            ? WorkspaceIconSource().icon(atPath: original).map(LinkBadge.badged)
            : WorkspaceIconSource().icon(atPath: shownPath)
        var facts = ViewerCardFacts(
            card: card, icon: icon,
            // As the Kind column names it.
            kind: FileKind.kind(forPath: shownPath),
            size: values?.isPackage == true ? nil : Int64(values?.fileSize ?? size ?? 0),
            modified: values?.contentModificationDate)
        let originalURL = original.url(isDirectory: false)
        switch card {
        case .app:
            facts.extra = ViewerCard.extraLine(
                card, version: Bundle(url: originalURL)?.infoDictionary?["CFBundleShortVersionString"] as? String,
                original: nil, address: nil)
        case .link:
            facts.extra = ViewerCard.extraLine(card, version: nil, original: original.string, address: nil)
        case .webLink:
            facts.appName = URL(string: "https://www.apple.com").flatMap(appName(toOpen:))
            facts.extra = ViewerCard.extraLine(
                card, version: nil, original: nil, address: WebLinkFile.address(in: originalURL))
        case .installer, .other:
            facts.appName = appName(toOpen: originalURL)
        case .folder:
            // As the folder lists it, without what is hidden; no size, which is worked out only when asked. The home
            // folder's Desktop, Documents and Downloads aren't read for it: macOS would ask for permission first, though
            // nothing was opened.
            facts.size = nil
            if !FinderTags.asksPermission(original) {
                let items = try? FileManager.default.contentsOfDirectory(
                    at: original.url(isDirectory: true), includingPropertiesForKeys: [],
                    options: .skipsHiddenFiles)
                facts.extra = ViewerCard.extraLine(card, version: nil, original: nil, address: nil, items: items?.count)
            }
        case .archive, .diskImage:
            break
        }
        return facts
    }

    /// The name of the app macOS opens `url` in, as Finder writes it, without ".app".
    static func appName(toOpen url: URL) -> String? {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return nil }
        let name = FileManager.default.displayName(atPath: app.path)
        return name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}

/// The address a web link file holds: Safari's `.webloc` and the older `.inetloc` are property lists with a `URL`,
/// Windows' `.url` an INI file with a `URL=` line.
enum WebLinkFile {
    static func address(in url: URL) -> String? {
        guard let data = try? Data(contentsOf: url), data.count < 1024 * 1024 else { return nil }
        return address(in: data)
    }

    static func address(in data: Data) -> String? {
        if let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            let address = list["URL"] as? String
        {
            return address
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("url=") { return String(trimmed.dropFirst(4)) }
        }
        return nil
    }
}
