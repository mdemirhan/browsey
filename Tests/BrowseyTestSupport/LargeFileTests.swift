import Foundation

/// Tests that write files of 80 to 150 MB guard copy code that rarely changes: they run only when
/// `BROWSEY_LARGE_FILE_TESTS=1`. Use as `@Test(.enabled(if: LargeFileTests.enabled))`. A release runs them. They are
/// the only tests of a copy stopped inside a file with nothing left half written, and of a full disk failing the
/// copy where it once hung.
public enum LargeFileTests {
    public static var enabled: Bool {
        ProcessInfo.processInfo.environment["BROWSEY_LARGE_FILE_TESTS"] == "1"
    }
}
