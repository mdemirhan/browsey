// The paths the engine writes find their folder and name as NodePath does (Sources/BrowseyFoundation/DiskPath.swift)
import BrowseyFoundation
import Testing

@testable import BrowseyOperations

struct ExecutionPathsTests {
    @Test(arguments: [
        "/", "/a", "/a/b", "/a/b/", "/a//b", "//a", "a", "a/b", "", "/Café/naïve.txt", "/a/.hidden", "/a/b c/d e.txt",
        "/🎉/👩‍👩‍👧‍👦.txt", "///", "/a/b//",
    ])
    func answersAsNodePathDoes(path: String) {
        #expect(DiskPath(path).parent.string.unicodeScalars.elementsEqual(NodePath.dirname(path).unicodeScalars))
        #expect(DiskPath(path).name.unicodeScalars.elementsEqual(NodePath.basename(path).unicodeScalars))
    }
}
