// What an earlier launch saved under another spelling of a folder's path goes to the spelling a listing gives
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

struct SavedSpellingsTests {
    static let composed = SavedPathsTests.composed
    static let decomposed = SavedPathsTests.decomposed
    static let noOtherHome = SavedSpellings.Home(system: "/Users/demo", real: "/Users/demo")

    private func bytes(_ paths: [String?]) -> [[UInt8]?] { paths.map { $0.map { Array($0.utf8) } } }
    private func bytes(_ paths: [DiskPath?]) -> [[UInt8]?] { paths.map { $0.map { Array($0.string.utf8) } } }

    private static func tab(_ path: String?, second: String? = nil) -> OpenTabPreference {
        SavedPathsTests.tab(path, second: second)
    }

    private static func tabView(_ left: String, _ right: String? = nil, id: String = "tab-view-1") -> TabView {
        SavedPathsTests.tabView(left, right, id: id)
    }

    // MARK: The spellings an earlier launch may have saved

    @Test func aPathWithNoAccentHasNoOtherSpelling() {
        #expect(SavedSpellings.earlier(of: "/Users/demo/Documents/Work", home: Self.noOtherHome).isEmpty)
        #expect(SavedSpellings.earlier(of: "/", home: Self.noOtherHome).isEmpty)
        #expect(DiskPath("/Users/demo/Documents").asAURLSpells() == nil)
    }

    @Test func aFolderMayHaveBeenSavedAsAURLSpellsItAndSoMayTheFoldersAboveIt() {
        let inside = Self.composed.string + "/2019"
        let earlier = SavedSpellings.earlier(of: DiskPath(inside), home: Self.noOtherHome)

        #expect(
            earlier == [
                SavedSpellings.Earlier(old: DiskPath(Self.decomposed.string + "/2019"), path: DiskPath(inside)),
                SavedSpellings.Earlier(old: Self.decomposed, path: Self.composed),
            ])
        // A path a `URL` spells as the disk does may have been saved with its accents composed.
        #expect(
            SavedSpellings.earlier(of: Self.decomposed, home: Self.noOtherHome)
                == [SavedSpellings.Earlier(old: Self.composed, path: Self.decomposed)])
    }

    // A folder the disk lists decomposed (HFS+, or a FAT disk holding the name so this mount) may have been saved
    // with its accent composed: that spelling is guessed too, for it and the folders above it. A plain path has none.
    @Test func earlierGuessesTheComposedSpellingOfAFolderListedDecomposed() {
        let listed = DiskPath("/p/cafe\u{301}/2019")
        let earlier = SavedSpellings.earlier(of: listed, home: Self.noOtherHome)
        #expect(earlier.contains(SavedSpellings.Earlier(old: "/p/caf\u{E9}/2019", path: listed)))
        #expect(earlier.contains(SavedSpellings.Earlier(old: "/p/caf\u{E9}", path: "/p/cafe\u{301}")))
        #expect(earlier.allSatisfy { $0.old != $0.path })
        #expect(SavedSpellings.earlier(of: "/p/plain/2019", home: Self.noOtherHome).isEmpty)
    }

    // A home folder the system names by a link was saved by that name.
    @Test func aFolderInAHomeTheSystemNamesOtherwiseMayHaveBeenSavedByThatName() {
        let home = SavedSpellings.Home(system: "/Users/demo", real: "/Volumes/Data/demo")
        #expect(
            SavedSpellings.earlier(of: "/Volumes/Data/demo/Desktop", home: home) == [
                SavedSpellings.Earlier(old: "/Users/demo/Desktop", path: "/Volumes/Data/demo/Desktop"),
                SavedSpellings.Earlier(old: "/Users/demo", path: "/Volumes/Data/demo"),
            ])
        #expect(SavedSpellings.earlier(of: "/Volumes/Data/demolition", home: home).isEmpty)
        #expect(SavedSpellings.earlier(of: "/Volumes/Data", home: home).isEmpty)
        // With an accent as well, by that name as a `URL` spells it too.
        let accented = SavedSpellings.earlier(of: DiskPath("/Volumes/Data/demo/caf\u{E9}"), home: home)
        #expect(
            accented.map(\.old) == [
                DiskPath("/Volumes/Data/demo/cafe\u{301}"), DiskPath("/Users/demo/caf\u{E9}"),
                DiskPath("/Users/demo/cafe\u{301}"), "/Users/demo",
            ])
    }

    // A folder the disk holds decomposed in a home the system names by a link may have been saved composed by that
    // name: guessed too.
    @Test func aFolderHeldDecomposedInAHomeNamedOtherwiseMayHaveBeenSavedComposedByThatName() {
        let home = SavedSpellings.Home(system: "/Users/demo", real: "/Volumes/Data/demo")
        let earlier = SavedSpellings.earlier(of: "/Volumes/Data/demo/cafe\u{301}", home: home)
        #expect(
            earlier.contains(
                SavedSpellings.Earlier(old: "/Users/demo/caf\u{E9}", path: "/Volumes/Data/demo/cafe\u{301}")))
    }

    // A folder saved with its parts spelled each its own way (a FAT disk holding "Café" composed and "Été" inside it
    // decomposed) is found among what is saved by its text, for the disk to confirm; a path with no accent asks
    // nothing of what is saved.
    @Test func whatIsSavedSpelledOtherwisePartByPartIsFound() {
        let listed = DiskPath("/V/Caf\u{E9}/E\u{301}te\u{301}")
        let mixed = DiskPath("/V/Cafe\u{301}/\u{C9}t\u{E9}")
        let found = SavedSpellings.savedOtherwise(of: listed, among: [mixed, "/V/plain", listed])
        #expect(found == [SavedSpellings.Earlier(old: mixed, path: listed)])
        #expect(!SavedSpellings.earlier(of: listed, home: Self.noOtherHome).contains { $0.old == mixed })
        let parent = SavedSpellings.savedOtherwise(of: listed, among: ["/V/Cafe\u{301}"])
        #expect(parent == [SavedSpellings.Earlier(old: "/V/Cafe\u{301}", path: "/V/Caf\u{E9}")])
        #expect(SavedSpellings.savedOtherwise(of: "/V/plain/x", among: [mixed]).isEmpty)
        // Under the system's name for home too.
        let home = SavedSpellings.Home(system: "/Users/demo", real: "/Volumes/Data/demo")
        let inHome = DiskPath("/Volumes/Data/demo/Caf\u{E9}/E\u{301}te\u{301}")
        let savedByName = DiskPath("/Users/demo/Cafe\u{301}/\u{C9}t\u{E9}")
        #expect(
            SavedSpellings.savedOtherwise(of: inHome, among: [savedByName], home: home)
                == [SavedSpellings.Earlier(old: savedByName, path: inHome)])
        #expect(SavedSpellings.savedOtherwise(of: inHome, among: [savedByName]).isEmpty)
        #expect(SavedSpellings.savedOtherwise(of: inHome, among: ["/Users/demolition/Caf\u{E9}"], home: home).isEmpty)
    }

    // What is saved under a spelling the disk may hold for the folder listed is what is looked for: each kind of
    // thing saved, and a favorite's row in a sidebar, by its bytes, part by part too; the folder's own spelling and
    // a path saved under it are not another's.
    @Test func whatIsHeldUnderAnotherSpellingIsFoundInEachPlaceItIsSaved() {
        let listed = DiskPath("/V/Caf\u{E9}/E\u{301}te\u{301}")
        let mixed = DiskPath("/V/Cafe\u{301}/\u{C9}t\u{E9}")
        let decomposed = DiskPath("/V/Cafe\u{301}/E\u{301}te\u{301}")
        let earlier = SavedSpellings.earlier(of: listed, home: Self.noOtherHome)
        #expect(earlier.contains { $0.old == decomposed })
        func held(
            favorites: [DiskPath] = [], views: [DiskPath] = [], visits: [DiskPath] = [], destinations: [DiskPath] = [],
            rows: [DiskPath] = []
        ) -> [[UInt8]] {
            var preferences = AppPreferences.defaults()
            preferences.favorites = favorites.map { FavoritePreference(path: $0, icon: .folder) }
            return SavedSpellings.held(
                of: listed, earlier: earlier, home: Self.noOtherHome, preferences: preferences,
                views: FolderViews(views.map { FolderView(path: $0, keeps: FolderViewKeeps(view: .icons)) }),
                visits: visits.map { VisitedFolder(path: $0, visits: []) },
                destinations: destinations.map { VisitedFolder(path: $0, visits: []) }, rows: rows
            ).map { Array($0.old.string.utf8) }
        }
        let other = [Array(mixed.string.utf8)]
        #expect(held(favorites: [mixed]) == other)
        #expect(held(views: [mixed]) == other)
        #expect(held(visits: [mixed]) == other)
        #expect(held(destinations: [mixed]) == other)
        // A row of a favorite another window took over: only the sidebar still names the old spelling.
        #expect(held(rows: [mixed]) == other)
        #expect(held(visits: [decomposed]) == [Array(decomposed.string.utf8)])
        #expect(held(favorites: [listed], views: [listed], visits: [listed], rows: [listed]).isEmpty)
        #expect(held().isEmpty)
    }

    // The look through what is saved, as a folder with an accent is listed, with a well-used app's lists: 500 visits,
    // 50 Move To folders, 200 folders' views and 30 favorites, all accented, none of them the folder's.
    @Test func theLookThroughWhatIsSavedIsCheap() {
        let listed = DiskPath("/Users/demo/Photos/Caf\u{E9}/E\u{301}te\u{301} 2019")
        func paths(_ count: Int, _ kind: String) -> [DiskPath] {
            (0..<count).map { DiskPath("/Users/demo/\(kind) \($0 % 40)/R\u{E9}sum\u{E9} \($0)/Caf\u{E9}") }
        }
        var preferences = AppPreferences.defaults()
        preferences.favorites = paths(30, "Favorite").map { FavoritePreference(path: $0, icon: .folder) }
        let views = FolderViews(paths(200, "View").map { FolderView(path: $0, keeps: FolderViewKeeps(view: .icons)) })
        let visits = paths(500, "Visit").map { VisitedFolder(path: $0, visits: []) }
        let destinations = paths(50, "Destination").map { VisitedFolder(path: $0, visits: []) }
        let (held, seconds) = CPUTime.measureThread {
            SavedSpellings.held(
                of: listed, earlier: SavedSpellings.earlier(of: listed, home: Self.noOtherHome), home: Self.noOtherHome,
                preferences: preferences, views: views, visits: visits, destinations: destinations, rows: [])
        }
        #expect(held.isEmpty)
        #expect(seconds < 0.003, "\(seconds)")
    }

    // MARK: Home, where saved tabs come back

    // A path saved under an earlier spelling of home (the system's name, or as a `URL` spells either) comes back
    // under home as the disk spells it; a sibling whose name only starts the same, and any other path, are left.
    @Test func respellingHomeLeavesOtherPathsAsTheyAre() {
        let home = SavedSpellings.Home(system: "/Users/demo", real: "/Volumes/Donn\u{E9}es/demo")
        #expect(
            SavedSpellings.respellingHome("/Volumes/Donne\u{301}es/demo/Projects", home: home)
                == "/Volumes/Donn\u{E9}es/demo/Projects")
        #expect(SavedSpellings.respellingHome("/Users/demo/.Trash", home: home) == "/Volumes/Donn\u{E9}es/demo/.Trash")
        #expect(SavedSpellings.respellingHome("/Users/demo", home: home) == home.real)
        #expect(SavedSpellings.respellingHome(home.real, home: home) == home.real)
        #expect(SavedSpellings.respellingHome("/Users/demolition", home: home) == "/Users/demolition")
        #expect(
            SavedSpellings.respellingHome("/Volumes/Donne\u{301}es/demolition", home: home)
                == "/Volumes/Donne\u{301}es/demolition")
        #expect(SavedSpellings.respellingHome("/tmp/x", home: home) == "/tmp/x")
        #expect(SavedSpellings.respellingHome("/Users/demo/x", home: Self.noOtherHome) == "/Users/demo/x")
    }

    // A saved tab's folder, tree's top, favorite and Viewer file, and its second pane's, come back under home.
    @Test func aSavedTabsPathsComeBackUnderHome() {
        let home = SavedSpellings.Home(system: "/Users/demo", real: "/Volumes/Data/demo")
        var tab = Self.tab("/Users/demo/a", second: "/Users/demo/b")
        tab.treeRootPath = "/Users/demo"
        tab.favoritePath = "/Users/demo/a"
        tab.viewer = ViewerPreference(path: "/Users/demo/a/x.md")
        let back = SavedSpellings.respellingHome(tab, home: home)
        #expect(back.path == "/Volumes/Data/demo/a" && back.treeRootPath == "/Volumes/Data/demo")
        #expect(back.favoritePath == "/Volumes/Data/demo/a" && back.viewer?.path == "/Volumes/Data/demo/a/x.md")
        #expect(back.secondPane?.path == "/Volumes/Data/demo/b")
    }

    // A window view's tab not shown yet comes back with the folders it is to take under home too.
    @Test func aWaitingTabsFoldersComeBackUnderHome() {
        let home = SavedSpellings.Home(system: "/Users/demo", real: "/Volumes/Data/demo")
        var tab = Self.tab("/Users/demo/a")
        tab.keepsWaiting = TabViewKeeps(
            panes: 2, left: PaneKeeps(folder: "/Users/demo/l"), right: PaneKeeps(folder: "/tmp/r"))
        let back = SavedSpellings.respellingHome(tab, home: home)
        #expect(back.keepsWaiting?.folders == ["/Volumes/Data/demo/l", "/tmp/r"])
    }

    // A window view's own tab, and the folder new windows open in, saved under the old spelling, go to the listing's.
    @Test func aWindowViewsFoldersAndNewWindowsFolderSavedUnderTheOldSpellingAreHeld() throws {
        let (old, path) = (Self.decomposed, Self.composed)
        let views = [
            WindowView(
                id: "w", name: "W",
                tabs: [.plain, .own(TabViewKeeps(panes: 1, pane: PaneKeeps(folder: old))), "tab-view-1"])
        ]
        var preferences = AppPreferences.defaults()
        preferences.windowViews = views
        #expect(SavedSpellings.preferencesHold(old, preferences))
        let taken = try #require(SavedSpellings.windowViews(views, from: old, to: path))
        #expect(bytes(taken[0].tabs.flatMap { $0.ownKeeps?.folders ?? [] }) == bytes([path]))
        #expect(taken[0].tabs[0] == .plain && taken[0].tabs[2] == "tab-view-1")
        #expect(SavedSpellings.windowViews(taken, from: old, to: path) == nil)
        preferences.windowViews = taken
        #expect(!SavedSpellings.preferencesHold(old, preferences))
        preferences.newWindowsFolder = old
        #expect(SavedSpellings.preferencesHold(old, preferences))
    }

    // MARK: Taking over

    @Test func aFavoriteSavedUnderTheOldSpellingKeepsItsPlaceAndIcon() throws {
        let favorites = [
            FavoritePreference(path: "/Applications", icon: .applications),
            FavoritePreference(path: Self.decomposed, icon: .star),
            FavoritePreference(path: "/Users/demo/Documents", icon: .documents),
        ]
        let (old, path) = (Self.decomposed, Self.composed)

        let taken = try #require(SavedSpellings.favorites(favorites, from: old, to: path))

        #expect(bytes(taken.map(\.path)) == bytes(["/Applications", Self.composed, "/Users/demo/Documents"]))
        #expect(taken.map(\.icon) == [.applications, .star, .documents])
        // Once: nothing is left under the old spelling.
        #expect(SavedSpellings.favorites(taken, from: old, to: path) == nil)
        #expect(SavedSpellings.favorites(favorites, from: path, to: path) == nil)
        // A folder that is a favorite under both is listed once, as its listing spells it.
        let both = favorites + [FavoritePreference(path: Self.composed, icon: .folder)]
        let once = try #require(SavedSpellings.favorites(both, from: old, to: path))
        #expect(bytes(once.map(\.path)) == bytes(["/Applications", "/Users/demo/Documents", Self.composed]))
    }
    @Test func aTabViewsFoldersSavedUnderTheOldSpellingGoToTheListings() throws {
        let views = [
            Self.tabView(Self.decomposed.string, Self.decomposed.string),
            Self.tabView("/tmp", "/Users/demo", id: "tab-view-2"),
        ]
        let (old, path) = (Self.decomposed, Self.composed)
        var preferences = AppPreferences.defaults()
        preferences.tabViews = views
        #expect(SavedSpellings.preferencesHold(old, preferences))
        #expect(!SavedSpellings.preferencesHold(path, preferences))

        let taken = try #require(SavedSpellings.tabViews(views, from: old, to: path))

        #expect(bytes(taken[0].keeps.folders) == bytes([Self.composed, Self.composed]))
        #expect(taken[1] == views[1])
        #expect(SavedSpellings.tabViews(taken, from: old, to: path) == nil)
        preferences.tabViews = taken
        #expect(!SavedSpellings.preferencesHold(old, preferences))
    }
}
