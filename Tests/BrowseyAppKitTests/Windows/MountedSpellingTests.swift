// A disk's notice that it went, against the mount table's spelling of its folder in /Volumes
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct MountedSpellingTests {
    private let composed = DiskPath("/Volumes/Donn\u{E9}es")
    private let decomposed = DiskPath("/Volumes/Donne\u{301}es")

    // A disk mounted at a folder spelled composed goes by that folder, though its notice spells it as a URL does,
    // with the accent apart.
    @Test func theNoticeOfADiskInVolumesIsTheMountTablesSpelling() {
        let mounted: Set<DiskPath> = [composed, "/Volumes/Backup"]
        #expect(ExplorerWindows.mountedSpelling(of: decomposed, among: mounted) == composed)
        #expect(ExplorerWindows.mountedSpelling(of: composed, among: mounted) == composed)
        #expect(ExplorerWindows.mountedSpelling(of: "/Volumes/Backup", among: mounted) == "/Volumes/Backup")
    }

    // A disk the mount table didn't have, or one mounted outside /Volumes, is left to the disk to spell.
    @Test func aDiskTheMountTableDidntHaveOrOutsideVolumesIsNotMatched() {
        #expect(ExplorerWindows.mountedSpelling(of: decomposed, among: ["/Volumes/Backup"]) == nil)
        let own = DiskPath("/Users/demo/Donn\u{E9}es")
        #expect(ExplorerWindows.mountedSpelling(of: DiskPath("/Users/demo/Donne\u{301}es"), among: [own]) == nil)
        #expect(ExplorerWindows.mountedSpelling(of: "/Volumes", among: ["/Volumes"]) == nil)
    }
}
