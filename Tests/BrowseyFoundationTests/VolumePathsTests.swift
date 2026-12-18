import Testing

@testable import BrowseyFoundation

@Suite struct VolumePathsTests {
    @Test func putsPathsUnderVolumesOnThatVolume() {
        #expect(VolumePaths.volumeRootPath("/Volumes/Backup") == "/Volumes/Backup")
        #expect(VolumePaths.volumeRootPath("/Volumes/Backup/") == "/Volumes/Backup")
        #expect(VolumePaths.volumeRootPath("/Volumes/Backup/Photos/2024") == "/Volumes/Backup")
        #expect(VolumePaths.volumeRootPath("/Volumes/My Disk/a.txt") == "/Volumes/My Disk")
        #expect(VolumePaths.volumeRootPath("/Volumes/Backup/Photos") == "/Volumes/Backup")
        #expect(VolumePaths.volumeRootPath("/Volumes/Backup/a/b") == "/Volumes/Backup")
    }

    // A path as long as its root is that root only when it starts at the top: a one-byte relative path is on the
    // startup volume, as its text says.
    @Test func aOneBytePathIsItsOwnRootOnlyWhenItIsTheTop() {
        #expect(VolumePaths.volumeRootPath(DiskPath("/")) == "/")
        #expect(VolumePaths.volumeRootPath(DiskPath("a")) == "/")
        #expect(VolumePaths.volumeRootPath(DiskPath(".")) == "/")
        #expect(VolumePaths.volumeRootPath(DiskPath("/Volumes/Backup")) == "/Volumes/Backup")
        #expect(VolumePaths.volumeRootPath(DiskPath("/Volumes/Backup/a")) == "/Volumes/Backup")
    }

    @Test func putsEverythingElseOnTheStartupVolume() {
        #expect(VolumePaths.volumeRootPath("/") == "/")
        #expect(VolumePaths.volumeRootPath("/Users/demo/a.txt") == "/")
        #expect(VolumePaths.volumeRootPath("/Users/me") == "/")
        #expect(VolumePaths.volumeRootPath("/Volumes") == "/")
        #expect(VolumePaths.volumeRootPath("/Volumes/") == "/")
        // Only the top-level /Volumes folder holds mount points.
        #expect(VolumePaths.volumeRootPath("/Users/demo/Volumes/Backup") == "/")
        #expect(VolumePaths.volumeRootPath("/Users/x/Volumes/y") == "/")
        #expect(VolumePaths.volumeRootPath("/VolumesX/Backup") == "/")
        #expect(VolumePaths.volumeRootPath("/VolumesX/y") == "/")
    }

    // A name that starts with a combining mark joins the slash before it into one Character: the slash still ends
    // the disk's name, and still ends /Volumes.
    @Test func aNameStartingWithACombiningMarkStillSplitsAtItsSlash() {
        #expect(VolumePaths.volumeRootPath("/Volumes/Disk/\u{301}foo/bar") == "/Volumes/Disk")
        #expect(VolumePaths.volumeRootPath("/Volumes/Disk/\u{301}foo") == "/Volumes/Disk")
        #expect(VolumePaths.volumeRootPath("/Volumes/\u{301}Disk/a") == "/Volumes/\u{301}Disk")
        #expect(VolumePaths.isVolumeRootPath("/Volumes/\u{301}Disk"))
        #expect(!VolumePaths.isVolumeRootPath("/Volumes/Disk/\u{301}foo"))
        #expect(VolumePaths.volumeRootPath("/Users/\u{301}a") == "/")
    }

    @Test func rootPaths() {
        #expect(VolumePaths.isVolumeRootPath("/"))
        #expect(VolumePaths.isVolumeRootPath("/Volumes/Backup"))
        #expect(!VolumePaths.isVolumeRootPath("/Volumes/Backup/a"))
    }
}
