// The checks recovery makes before it touches an item: only names this app gives what it hides are moved or removed
import Testing

@testable import BrowseyOperations

struct HiddenNameTests {
    // A Replace's hidden item: a dot, the name, ".browsey-" and 8 lowercase hex digits. Anything else may be the
    // user's own file, however close.
    @Test(arguments: [
        (".a.txt.browsey-0000abcd", true), (".x.browsey-0a1b2c3d", true), ("..browsey-00000000", true),
        (".a.txt.browsey-000abcd", false), (".a.txt.browsey-00000abcd0", false),
        (".a.txt.browsey-0000ABCD", false), ("a.txt.browsey-0000abcd", false), ("x.browsey-0000000g", false),
        (".x.browsey-0000000g", false), (".a.txt-browsey-0000abcd", false), (".browsey-0000abcd", false),
        (".a.txt.browsey-0000abcd ", false), ("", false),
    ])
    func aReplacesHiddenNameIsTheAppsOnly(name: String, isStaging: Bool) {
        #expect(isStagingName(name) == isStaging)
    }

    // A rename of several hides an item under ".browsey-rename-" and 12 lowercase hex digits.
    @Test(arguments: [
        (".browsey-rename-0a1b2c3d4e5f", true), (".browsey-rename-0a1b2c3d4e5", false),
        (".browsey-rename-0a1b2c3d4e5f6", false), (".browsey-rename-0A1B2C3D4E5F", false),
        ("browsey-rename-0a1b2c3d4e5f", false), ("x.browsey-rename-0a1b2c3d4e5f", false),
        (".browsey-rename-0a1b2c3d4e5g", false), (".browsey-rename-", false),
    ])
    func aRenamesHiddenNameIsTheAppsOnly(name: String, isTemporary: Bool) {
        #expect(BatchRenameExecution.isTemporaryName(name) == isTemporary)
    }
}
