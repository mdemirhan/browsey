// The Info panel's preview is of one file by its path's bytes: a twin spelled otherwise is another file's
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

/// A provider that answers every ask at once with a picture, and keeps the paths asked.
private final class PathsProvider: ThumbnailProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var paths: [DiskPath] = []

    var asked: [[UInt8]] { lock.withLock { paths.map { Array($0.string.utf8) } } }

    func response(path: DiskPath, size: Int, knownVersion: String?) async -> ThumbnailResponse {
        lock.withLock { paths.append(path) }
        let picture = ThumbnailPicture(image: NSImage(size: NSSize(width: 40, height: 30)), isOpaque: true)
        return ThumbnailResponse(version: "1", unchanged: false, picture: picture)
    }
}

@MainActor
struct InfoIconPreviewTests {
    // The preview asked again for the same file, as it was, keeps the picture drawn; asked for the file's twin spelled
    // otherwise, which a disk can keep as another file, the icon shows until the twin's own preview comes.
    @Test func aTwinSpelledOtherwiseIsAnotherFilesPreview() async {
        let provider = PathsProvider()
        let store = ThumbnailStore(provider: provider, pressure: MemoryPressure())
        let view = InfoIconView(frame: NSRect(x: 0, y: 0, width: 64, height: 64))
        let composed = DiskPath("/f/caf\u{E9}.jpg")
        let decomposed = DiskPath("/f/cafe\u{301}.jpg")

        view.showPreview(path: composed, kind: .file, version: "1", store: store)
        #expect(await waitUntil { view.picture != nil })
        let asked = provider.asked.count
        view.showPreview(path: composed, kind: .file, version: "1", store: store)
        #expect(view.picture != nil)
        #expect(provider.asked.count == asked)

        view.showPreview(path: decomposed, kind: .file, version: "1", store: store)
        #expect(view.picture == nil)
    }
}
