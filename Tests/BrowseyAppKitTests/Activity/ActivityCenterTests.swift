// What the Activity list hears of the disk images being opened, and its Stop for one
import BrowseyFileSystem
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct ActivityCenterTests {
    /// A center that lists nothing else.
    private func center() -> ActivityCenter {
        let center = ActivityCenter()
        center.jobs = { nil }
        center.runs = { [] }
        return center
    }

    // An image being opened is listed from the moment it begins; its row's Stop asks the opener to stop that image;
    // once it ended its row says how, and it is no longer listed.
    @Test func aDiskImageBeingOpenedIsListedAndItsStopReachesTheOpener() throws {
        let center = center()
        var stopped: [String] = []
        center.stopDiskImage = { stopped.append($0.string) }
        center.diskImageOpening("/Volumes/Share/Backup.dmg", ended: nil)
        center.diskImageOpening("/Users/demo/Install.dmg", ended: nil)
        center.refresh()
        #expect(center.items.map(\.title) == ["Backup.dmg", "Install.dmg"])
        let row = try #require(center.items.first)
        #expect(center.outcome(of: row) == nil)
        center.stop(row)
        #expect(stopped == ["/Volumes/Share/Backup.dmg"])
        center.diskImageOpening("/Volumes/Share/Backup.dmg", ended: .stopped)
        center.diskImageOpening("/Users/demo/Install.dmg", ended: .failed)
        center.refresh()
        #expect(center.items.isEmpty)
        #expect(center.outcome(of: row) == .stopped)
        #expect(ActivityList.endedDetail(row.kind, center.outcome(of: row)) == "Stopped")
        // Its Stop, pressed in a list still open once it ended, asks nothing more.
        center.stop(row)
        #expect(stopped == ["/Volumes/Share/Backup.dmg"])
        // Opened again, it is listed again, with no end yet.
        center.diskImageOpening("/Volumes/Share/Backup.dmg", ended: nil)
        center.refresh()
        #expect(center.outcome(of: try #require(center.items.first)) == nil)
    }

    // Two images whose names differ only in how an accent is spelled are two images: each row's Stop and end are its
    // own. Only the latest ends are kept, as a row shows its end as the list hears of it.
    @Test func imagesSpelledApartAreApartAndOnlyTheLatestEndsAreKept() throws {
        let center = center()
        var stopped: [String] = []
        center.stopDiskImage = { stopped.append($0.string) }
        let composed = "/Volumes/X/caf\u{E9}.dmg"
        let decomposed = "/Volumes/X/cafe\u{301}.dmg"
        center.diskImageOpening(DiskPath(composed), ended: nil)
        center.diskImageOpening(DiskPath(decomposed), ended: nil)
        center.refresh()
        try #require(center.items.count == 2)
        let second = center.items[1]
        center.stop(second)
        #expect(stopped.map { Array($0.utf8) } == [Array(decomposed.utf8)])
        center.diskImageOpening(DiskPath(decomposed), ended: .stopped)
        center.refresh()
        try #require(center.items.count == 1, "the other one is still being opened")
        #expect(center.outcome(of: second) == .stopped)
        #expect(center.outcome(of: center.items[0]) == nil)
        for index in 0...ActivityCenter.diskImageEndsKept {
            center.diskImageOpening("/Volumes/X/\(index).dmg", ended: .failed)
        }
        #expect(center.outcome(of: second) == nil, "let go once enough images ended since")
    }
}
