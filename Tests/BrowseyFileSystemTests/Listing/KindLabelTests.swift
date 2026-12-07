// The Kind a listing shows for a package: the system's words, as for a file, where it names the package
import Foundation
import Testing

@testable import BrowseyFileSystem

@Suite struct KindLabelTests {
    private let labeler = KindLabeler(describer: { path in
        path.hasSuffix(".key") ? "Keynote Presentation" : path.hasSuffix(".app") ? "Something else" : nil
    })

    @Test func aPackageIsCalledWhatTheSystemCallsIt() {
        #expect(labeler.label(for: .bundle, path: "/Users/demo/Slides.key") == "Keynote Presentation")
        // The packages the app names itself keep their names, and one the system has no words for is a bundle.
        #expect(labeler.label(for: .bundle, path: "/Applications/Safari.app") == "Application")
        #expect(labeler.label(for: .bundle, path: "/Users/demo/Thing.plugin") == "Bundle")
        #expect(KindLabeler(describer: nil).label(for: .bundle, path: "/Users/demo/Slides.key") == "Bundle")
    }

    // A file the system can't describe (gone, or not readable) doesn't name the others with its extension: the app's
    // labeler lives as long as the app, and one such file would otherwise call every PDF "PDF File" from then on. A
    // kind found is asked once for its extension.
    @Test func aFileTheSystemCantDescribeDoesntNameTheOthersOfItsExtension() {
        let asked = LockedCount()
        let labeler = KindLabeler(describer: { path in
            asked.add()
            return path.hasSuffix("/gone.pdf") ? nil : "PDF document"
        })
        #expect(labeler.label(for: .file, path: "/Users/demo/gone.pdf") == "PDF File")
        #expect(labeler.label(for: .file, path: "/Users/demo/Paper.pdf") == "PDF document")
        #expect(labeler.label(for: .file, path: "/Users/demo/Other.pdf") == "PDF document")
        #expect(asked.count == 2)
    }
}

private final class LockedCount: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func add() { lock.withLock { value += 1 } }
}
