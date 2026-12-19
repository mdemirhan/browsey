import Foundation

/// What an earlier launch saved under another spelling of a folder's path. The app knows a folder by the path its
/// listing gives, which is the disk's spelling; it once knew it by a `URL`'s, which spells every accent decomposed,
/// and by the system's name for the home folder, which may be a link to it. A favorite, a folder's view, a
/// workspace's tab or a folder chosen in Move To saved then is still spelled that way, and a path is a folder's by
/// its bytes, so it no longer finds its folder.
///
/// When a folder is listed, the spellings it may have been saved under are worked out from its path (`earlier`), and
/// what is saved under one goes to the listing's spelling once the disk has said that the two paths are one folder.
/// Nothing here asks the disk, and nothing is matched loosely: to every function a path is its bytes.
public enum SavedSpellings {
    /// The home folder as the system names it (`NSHomeDirectory()`), which is how an earlier launch spelled it, and
    /// as the disk does (`DiskPath.home`): two paths when the first is a link, or leads through one.
    public struct Home: Equatable, Sendable {
        public var system: DiskPath
        public var real: DiskPath

        public init(system: DiskPath, real: DiskPath) {
            self.system = system
            self.real = real
        }
    }

    /// A folder as a listing spells it, and a path an earlier launch may have saved it under.
    public struct Earlier: Equatable, Sendable {
        public var old: DiskPath
        public var path: DiskPath

        public init(old: DiskPath, path: DiskPath) {
            self.old = old
            self.path = path
        }
    }

    /// The paths an earlier launch may have saved the folder listed as `listed` under, and each folder above it (a
    /// listing spells them all as the disk does): the path as a `URL` spells it, its accents composed (a folder the
    /// disk lists decomposed, or a FAT disk holding a name decomposed this mount, saved while it was held composed),
    /// and, for a folder in a home folder the system names by another path, that path in the home folder's place, as
    /// it is and as a `URL` spells it.
    /// None for a path with no accent outside such a home folder, which is nearly every folder: the work is a look
    /// at its bytes. They are guesses: whether one names the same folder is the disk's to say.
    public static func earlier(of listed: DiskPath, home: Home) -> [Earlier] {
        let homeIsRespelled = home.system != home.real && !home.real.string.isEmpty && !home.system.string.isEmpty
        let hasAccent = listed.string.utf8.contains { $0 >= 0x80 }
        guard hasAccent || (homeIsRespelled && listed.isAtOrInside(home.real)) else { return [] }
        var found: [Earlier] = []
        var folder = listed
        while folder.string.utf8.count > 1, folder.string.utf8.first == UInt8(ascii: "/") {
            var spellings: [DiskPath] = []
            if let decomposed = folder.asAURLSpells() { spellings.append(decomposed) }
            // Only a name with a scalar that composes gives another guess: the bytes are compared, not the text.
            let composed = DiskPath(folder.string.precomposedStringWithCanonicalMapping)
            if composed != folder { spellings.append(composed) }
            if let inSystemHome = inSystemHome(folder, home: home) {
                spellings.append(inSystemHome)
                if let decomposed = inSystemHome.asAURLSpells() { spellings.append(decomposed) }
                let composedInHome = DiskPath(inSystemHome.string.precomposedStringWithCanonicalMapping)
                if composedInHome != inSystemHome { spellings.append(composedInHome) }
            }
            for old in spellings where old != folder && !found.contains(where: { $0.old == old }) {
                found.append(Earlier(old: old, path: folder))
            }
            folder = folder.parent
        }
        return found
    }

    /// `folder`, inside home as the disk spells it, by the system's name for home; nil outside it, or where the
    /// system names home as the disk spells it.
    private static func inSystemHome(_ folder: DiskPath, home: Home) -> DiskPath? {
        guard home.system != home.real, !home.real.string.isEmpty, !home.system.string.isEmpty,
            folder.isAtOrInside(home.real)
        else { return nil }
        // Cut where the home folder's bytes end, which is at a slash or at the path's end.
        let rest = folder.string.utf8.index(folder.string.utf8.startIndex, offsetBy: home.real.string.utf8.count)
        return DiskPath(home.system.string + folder.string[rest...])
    }

    /// What is saved under a spelling of the folder listed as `listed`, or a folder above it, that no guess of
    /// `earlier` names: each part's accents may be spelled either way (a FAT disk holding "Café" composed and "Été"
    /// inside it decomposed), in home as the disk spells it or by the system's name for home. Found among `saved` by
    /// their text, as the disk would match them; whether one names the same folder is the disk's to say. None for a
    /// path with no accent, without a look at `saved`.
    public static func savedOtherwise(of listed: DiskPath, among saved: [DiskPath], home: Home? = nil) -> [Earlier] {
        guard listed.string.utf8.contains(where: { $0 >= 0x80 }), !saved.isEmpty else { return [] }
        // The folder and those above it, a handful, by their text: a `String` hashes and compares by canonical
        // equivalence, so each saved path is one lookup whichever way its accents are spelled, with no copy made.
        var folders: [String: DiskPath] = [:]
        var folder = listed
        while folder.string.utf8.count > 1, folder.string.utf8.first == UInt8(ascii: "/") {
            folders[folder.string] = folder
            if let home, let inSystemHome = inSystemHome(folder, home: home) { folders[inSystemHome.string] = folder }
            folder = folder.parent
        }
        var found: [Earlier] = []
        for old in saved {
            guard let folder = folders[old.string], old != folder, !found.contains(where: { $0.old == old }) else {
                continue
            }
            found.append(Earlier(old: old, path: folder))
        }
        return found
    }

    // MARK: Home, where saved tabs come back

    /// `path` with the home folder as the disk spells it (`home.real`) in place of an earlier spelling of it: the
    /// system's name for it, or either as a `URL` spells it. Each names the real home, on the system's own disk, so
    /// no disk is asked: a saved tab comes back by it before anything is listed. Any other path as it is.
    public static func respellingHome(_ path: DiskPath, home: Home) -> DiskPath {
        guard !home.real.string.isEmpty,
            let old = earlierHomes(home).first(where: { path.isAtOrInside($0) })
        else { return path }
        let rest = path.string.utf8.index(path.string.utf8.startIndex, offsetBy: old.string.utf8.count)
        return DiskPath(home.real.string + path.string[rest...])
    }

    /// The earlier spellings of home: the system's name for it, and either as a `URL` spells it. The system's name
    /// may be a link, which leads to home all the same.
    public static func earlierHomes(_ home: Home) -> [DiskPath] {
        [home.system, home.system.asAURLSpells(), home.real.asAURLSpells()]
            .compactMap { $0 }
            .filter { $0 != home.real && !$0.string.isEmpty }
    }

    /// The saved tab with each of its paths under an earlier spelling of home respelled (`respellingHome`): its
    /// folder, tree's top, favorite, Viewer view's file and its second pane's.
    public static func respellingHome(_ tab: OpenTabPreference, home: Home) -> OpenTabPreference {
        func respelled(_ path: DiskPath?) -> DiskPath? { path.map { respellingHome($0, home: home) } }
        var next = tab
        next.path = respelled(tab.path)
        next.treeRootPath = respelled(tab.treeRootPath)
        next.favoritePath = respelled(tab.favoritePath)
        next.viewer?.path = respelled(tab.viewer?.path)
        next.secondPane?.path = respelled(tab.secondPane?.path)
        next.secondPane?.viewer?.path = respelled(tab.secondPane?.viewer?.path)
        if let waiting = tab.keepsWaiting {
            var keeps = waiting
            for pane in [\TabViewKeeps.left, \.right, \.pane] {
                keeps[keyPath: pane]?.folder = respelled(waiting[keyPath: pane]?.folder)
            }
            next.keepsWaiting = keeps
        }
        return next
    }

    // MARK: Favorites

    /// The favorites with the one saved as `old` at `path`, in its place and with its icon; where `path` is a
    /// favorite already, the one saved as `old` goes, so the folder is listed once. Nil when none is saved as `old`.
    public static func favorites(_ favorites: [FavoritePreference], from old: DiskPath, to path: DiskPath)
        -> [FavoritePreference]?
    {
        guard old != path, let index = favorites.firstIndex(where: { $0.path == old }) else { return nil }
        var next = favorites
        if favorites.contains(where: { $0.path == path }) {
            next.remove(at: index)
        } else {
            next[index].path = path
        }
        return next
    }

    // MARK: Tabs and tab views

    /// The tab with each of its paths that is `old` (its folder, its second pane's, its favorite, its tree's top)
    /// spelled `path`. Nil when none is.
    public static func tab(_ tab: OpenTabPreference, from old: DiskPath, to path: DiskPath) -> OpenTabPreference? {
        var next = tab
        var changed = false
        func respelled(_ saved: DiskPath?) -> DiskPath? {
            guard let saved, saved == old else { return saved }
            changed = true
            return path
        }
        next.path = respelled(tab.path)
        next.treeRootPath = respelled(tab.treeRootPath)
        next.favoritePath = respelled(tab.favoritePath)
        if tab.secondPane != nil { next.secondPane?.path = respelled(tab.secondPane?.path) }
        return changed ? next : nil
    }

    /// The session with every path of it and of its tabs that is `old` spelled `path`. Nil when none is.
    public static func session(_ session: WindowSession, from old: DiskPath, to path: DiskPath) -> WindowSession? {
        var next = session
        var changed = false
        for index in session.openTabs.indices {
            if let tab = tab(session.openTabs[index], from: old, to: path) {
                next.openTabs[index] = tab
                changed = true
            }
        }
        func respelled(_ saved: DiskPath?) -> DiskPath? {
            guard let saved, saved == old else { return saved }
            changed = true
            return path
        }
        next.treeRootPath = respelled(session.treeRootPath)
        next.lastVisitedPath = respelled(session.lastVisitedPath)
        next.lastVisitedFavoritePath = respelled(session.lastVisitedFavoritePath)
        return changed ? next : nil
    }

    /// The tab views with every folder saved as `old` spelled `path`. Nil when no tab view has one.
    public static func tabViews(_ views: [TabView], from old: DiskPath, to path: DiskPath) -> [TabView]? {
        guard old != path else { return nil }
        var next = views
        var changed = false
        for index in views.indices {
            if let keeps = keeps(views[index].keeps, from: old, to: path) {
                next[index].keeps = keeps
                changed = true
            }
        }
        return changed ? next : nil
    }

    /// The window views with every folder of their tabs' own settings saved as `old` spelled `path`. Nil when no
    /// window view has one.
    public static func windowViews(_ views: [WindowView], from old: DiskPath, to path: DiskPath) -> [WindowView]? {
        guard old != path else { return nil }
        var next = views
        var changed = false
        for index in views.indices {
            for (place, tab) in views[index].tabs.enumerated() {
                guard let own = tab.ownKeeps, let keeps = keeps(own, from: old, to: path) else { continue }
                next[index].tabs[place] = .own(keeps)
                changed = true
            }
        }
        return changed ? next : nil
    }

    /// The settings a tab view, or a window view's tab, keeps, with each pane's folder saved as `old` spelled `path`.
    /// Nil when none is.
    private static func keeps(_ keeps: TabViewKeeps, from old: DiskPath, to path: DiskPath) -> TabViewKeeps? {
        var next = keeps
        var changed = false
        for pane in [\TabViewKeeps.left, \.right, \.pane] where keeps[keyPath: pane]?.folder == old {
            next[keyPath: pane]?.folder = path
            changed = true
        }
        return changed ? next : nil
    }

    // MARK: What is saved under a spelling

    /// Which of the spellings the folder listed as `listed` may have been saved under has something saved under it:
    /// `earlier`'s guesses that the favorites, the folders of the tab views and of the window views' own tabs, the
    /// folder new windows open in, the folders' views, the visits, the folders
    /// chosen in Move To or the favorites' rows in the sidebar (`rows`) hold, and, for a path with an accent, what
    /// they hold spelled otherwise part by part (`savedOtherwise`). In memory; whether one names the same folder is
    /// the disk's to say.
    public static func held(
        of listed: DiskPath, earlier: [Earlier], home: Home, preferences: AppPreferences, views: FolderViews,
        visits: [VisitedFolder], destinations: [VisitedFolder], rows: [DiskPath]
    ) -> [Earlier] {
        var held = earlier.filter {
            views.own($0.old) != nil || preferencesHold($0.old, preferences) || foldersHold($0.old, visits)
                || foldersHold($0.old, destinations) || rows.contains($0.old)
        }
        guard listed.string.utf8.contains(where: { $0 >= 0x80 }) else { return held }
        let saved =
            savedFolders(preferences) + views.byPath.keys + visits.map(\.path) + destinations.map(\.path) + rows
        for spelling in savedOtherwise(of: listed, among: saved, home: home)
        where !held.contains(where: { $0.old == spelling.old }) {
            held.append(spelling)
        }
        return held
    }

    /// Whether a favorite, a folder of a tab view or of a window view's own tab, or the folder new windows open in is
    /// saved as `old`.
    public static func preferencesHold(_ old: DiskPath, _ preferences: AppPreferences) -> Bool {
        savedFolders(preferences).contains(old)
    }

    /// The folders the preferences save: the favorites', the tab views', the window views' own tabs', and the one new
    /// windows open in.
    private static func savedFolders(_ preferences: AppPreferences) -> [DiskPath] {
        preferences.favorites.map(\.path) + preferences.tabViews.flatMap(\.keeps.folders)
            + preferences.windowViews.flatMap { $0.tabs.flatMap { $0.ownKeeps?.folders ?? [] } }
            + [preferences.newWindowsFolder].compactMap { $0 }
    }

    /// Whether a visit, or a folder chosen in Move To, is recorded as `old`.
    public static func foldersHold(_ old: DiskPath, _ folders: [VisitedFolder]) -> Bool {
        folders.contains { $0.path == old }
    }
}
