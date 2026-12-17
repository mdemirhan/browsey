// What the bar's filters ask of a listed item: only the groups asked are worked out, its date and rating read only for
// theirs, and tags changed here before the listing's
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

struct FilterFactsOfEntryTests {
    private func entry(_ name: String, tags: [String]? = nil) -> DirectoryEntry {
        var json: [String: Any] = [
            "path": "/f/\(name)", "name": name, "fileExtension": (name as NSString).pathExtension, "kind": "file",
            "isHidden": false, "isSymlink": false,
        ]
        if let tags { json["tagNames"] = tags }
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        return (try? JSONDecoder().decode(DirectoryEntry.self, from: data))!
    }

    @Test func onlyTheGroupsAskedAreWorkedOut() {
        var dateAsked = false
        var ratingAsked = false
        let facts = FilterFacts.of(
            entry("a.jpg", tags: ["Red"]), groups: [.category], changedTags: nil,
            date: {
                dateAsked = true
                return (true, 1)
            },
            rating: {
                ratingAsked = true
                return []
            })
        #expect(!dateAsked && !ratingAsked)
        #expect(facts.category == .category(.pictures))
        #expect(facts.tags == [.noTags] && facts.fileExtension == .unread && !facts.usesDateMs)
    }

    @Test func tagsChangedHereComeBeforeTheListings() {
        let item = entry("a.jpg", tags: ["Red"])
        let groups: Set<FilterGroup> = [.tags, .date, .rating]
        let listed = FilterFacts.of(
            item, groups: groups, changedTags: nil, date: { (true, 42) }, rating: { FilterValue.ratings(nil) })
        #expect(listed.tags == [.tag("Red")])
        #expect(listed.dateMs == 42 && listed.usesDateMs)
        #expect(listed.rating == FilterValue.ratings(nil))
        let changed = FilterFacts.of(
            item, groups: groups, changedTags: ["Blue"], date: { (false, nil) }, rating: { [] })
        #expect(changed.tags == [.tag("Blue")])
        #expect(!changed.usesDateMs)
    }
}
