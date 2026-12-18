import BrowseyFoundation
import BrowseyTestSupport
// Writing a text over its file: never over a version the edits weren't made to (another Mac's, on a share, which no
// watch tells of), and a file put back never over what is in its place now
import Foundation
import Testing

@testable import BrowseyAppKit

struct ViewerFileWriteTests {
    private func modified(_ path: String) -> Date? {
        (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate
    }

    private func text(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }

    // The version the edits were made to is replaced; one written since isn't, and stays as it was.
    @Test func aFileWrittenSinceTheVersionEditedIsntReplaced() throws {
        try withTemporaryDirectory(prefix: "viewer-write") { folder in
            let path = folder.path + "/notes.txt"
            try "theirs".write(toFile: path, atomically: false, encoding: .utf8)
            let read = try #require(modified(path))

            _ = try ViewerFile.write("mine", as: TextFormat(), to: DiskPath(path), puttingBack: false, expected: read)
            #expect(text(path) == "mine")

            // Written since, by another Mac: a date other than the one the edits know.
            let written = try #require(modified(path))
            try "another Mac's".write(toFile: path, atomically: false, encoding: .utf8)
            try FileManager.default.setAttributes(
                [.modificationDate: written.addingTimeInterval(60)], ofItemAtPath: path)
            #expect(throws: ViewerSaveError.changedOnDisk) {
                try ViewerFile.write(
                    "mine again", as: TextFormat(), to: DiskPath(path), puttingBack: false, expected: written)
            }
            #expect(text(path) == "another Mac's")
        }
    }

    // A date not known writes as before: nothing to compare with.
    @Test func noDateKnownWritesAsBefore() throws {
        try withTemporaryDirectory(prefix: "viewer-write") { folder in
            let path = folder.path + "/notes.txt"
            try "theirs".write(toFile: path, atomically: false, encoding: .utf8)

            _ = try ViewerFile.write("mine", as: TextFormat(), to: DiskPath(path), puttingBack: false, expected: nil)

            #expect(text(path) == "mine")
        }
    }

    // A file put back where it was goes where nothing is; another file there now, or a link there, even one that
    // leads nowhere, is left as it is.
    @Test func aFilePutBackNeverReplacesWhatIsThereNow() throws {
        try withTemporaryDirectory(prefix: "viewer-write") { folder in
            let path = folder.path + "/notes.txt"

            _ = try ViewerFile.write("mine", as: TextFormat(), to: DiskPath(path), puttingBack: true)
            #expect(text(path) == "mine")

            try "another".write(toFile: path, atomically: false, encoding: .utf8)
            #expect(throws: ViewerSaveError.somethingThere) {
                try ViewerFile.write("mine again", as: TextFormat(), to: DiskPath(path), puttingBack: true)
            }
            #expect(text(path) == "another")

            try FileManager.default.removeItem(atPath: path)
            try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: folder.path + "/nowhere")
            #expect(throws: ViewerSaveError.somethingThere) {
                try ViewerFile.write("mine again", as: TextFormat(), to: DiskPath(path), puttingBack: true)
            }
            #expect(FileManager.default.fileExists(atPath: folder.path + "/nowhere") == false)
        }
    }
}
