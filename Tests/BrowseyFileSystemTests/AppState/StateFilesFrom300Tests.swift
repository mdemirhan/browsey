// Every setting Browsey 3.0.0 writes to app-state.json and folder-views.json is read back by this version as it was
// written: what a published 3.x release wrote is read by every later 3.x
//
// The files in Tests/Recorded/3.0.0 were written by Browsey 3.0.0's own code (the `v3.0.0` tag), not by hand and not
// by this version, so they stay as they are:
// - every-setting.app-state.json: an app-state.json with every preference away from its default, tab views keeping
//   all a tab view keeps, window views, and two windows and a window closed last whose tabs have two panes, the
//   Viewer, filters and each pane's own sizes. It was read by 3.0.0's `AppStateReader` and written by its
//   `AppStateJSON`, as the app reads its file at launch and writes it back, and is that text.
// - app-state-cases.json: the files 3.0.0 wrote, the same way, for the inputs of its prefs-sanitize golden (each
//   saved state), its toolbar-sanitize golden (each saved toolbar), its shortcut-resolution golden (each set of
//   changed keys) and its view-resolution golden (each case's folder views, kept as a tab view's pane each). One case
//   to a line, the file as an object, its values as 3.0.0 wrote them.
// - folder-views-cases.json: the folder-views.json 3.0.0's `FolderViews` wrote for each view-resolution case's
//   folder views, as it read them, and for a folder's view keeping all a folder view keeps.
// The values away from their defaults were set in a test added to a copy of 3.0.0 for the purpose, and each file
// was checked there to read back in 3.0.0 to the same text, so every value in it is one 3.0.0 keeps.
//
// Each file is read as the app reads it at launch and written as the app writes it, and what is written is compared
// with what 3.0.0 wrote, value by value. A value that changed or is gone is a setting this version lost; the
// differences meant (a setting this version added) are listed below, each with its reason.
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyFileSystem

struct StateFilesFrom300Tests {
    /// A difference between what 3.0.0 wrote and what this version writes back after reading it.
    struct Difference: CustomStringConvertible {
        enum Kind: String { case changed, vanished, added }

        /// Where, as keys from the top of the file, an item of a list as `*`.
        var path: [String]
        var kind: Kind
        var wrote: JSONNode?
        var reads: JSONNode?

        var description: String {
            let place = path.joined(separator: ".")
            return switch kind {
            case .changed: "\(place): 3.0.0 wrote \(Self.text(wrote)), read as \(Self.text(reads))"
            case .vanished: "\(place): 3.0.0 wrote \(Self.text(wrote)), not read"
            case .added: "\(place): not in 3.0.0's file, written as \(Self.text(reads))"
            }
        }

        static func text(_ node: JSONNode?) -> String {
            guard let node, let data = try? JSONEncoder().encode(node) else { return "nothing" }
            return String(decoding: data, as: UTF8.self)
        }
    }

    /// A difference meant: a place, what happens there, the value this version writes there, and why. In a place, `*`
    /// is any key or item, and a place that starts with `**` is that place under any other.
    struct Expected {
        var path: [String]
        var kind: Difference.Kind
        var reads: JSONNode? = nil
        var reason: String

        func matches(_ difference: Difference) -> Bool {
            let place = path.first == "**" ? Array(path.dropFirst()) : path
            guard kind == difference.kind, reads == difference.reads, place.count <= difference.path.count,
                path.first == "**" || place.count == difference.path.count
            else { return false }
            return zip(place, difference.path.suffix(place.count)).allSatisfy { $0 == "*" || $0 == $1 }
        }
    }

    /// The differences meant: settings this version added since 3.0.0, which 3.0.0's files don't have and this
    /// version writes with the value a file without them gets, and names 3.0.0 didn't know either.
    static let expected: [Expected] = [
        Expected(
            path: ["preferences", "viewerZoomPhysicalPixels"], kind: .added, reads: .bool(false),
            reason:
                "added in 3.1: whether picture zoom in the Viewer scales by physical screen pixels on Retina; off at first"
        ),
        Expected(
            path: ["preferences", "viewerShowsHDR"], kind: .added, reads: .bool(true),
            reason: "added in 3.3: whether the Viewer shows HDR photos with the display's extra brightness; on at first"
        ),
        Expected(
            path: ["preferences", "viewerAutoAdjust"], kind: .added,
            reads: .object([
                "darken": .string("toSaveHighlights"), "compensationThirds": .number(0),
                "facesMayWhitenBackground": .bool(false), "colorAndTone": .bool(true), "pictures": .string("raw"),
            ]),
            reason:
                "added in 3.4: how Auto-Adjust meters exposure and what it adjusts; its exposure written only once chosen"
        ),
        Expected(
            path: ["preferences", "autoCalculateFolderSizesAlways"], kind: .added, reads: .bool(false),
            reason:
                "added in 3.4: folder sizes measured by themselves with the Info panel closed too (Always); off at first"
        ),
        Expected(
            path: ["preferences", "newWindowsOpenIn"], kind: .added, reads: .string("currentFolder"),
            reason: "added in 3.3: the folder New Tab and New Window open on; the folder they are opened from at first"),
        Expected(
            path: ["preferences", "newWindowsFolder"], kind: .added, reads: .null,
            reason: "added in 3.3: the folder New windows and tabs open in ▸ Other… chose; none at first"),
        Expected(
            path: ["preferences", "notificationsEnabled"], kind: .vanished,
            reason: "taken out in 3.3: notifications always show, so the switch that turned them off is gone"),
        Expected(
            path: ["preferences", "lastRunVersion"], kind: .added, reads: .null,
            reason: "added in 3.1: the version that ran last, so a newer one says once what is new; none before"),
        Expected(
            path: ["preferences", "textViewerSettings", "opensPreview"], kind: .added, reads: .bool(true),
            reason: "added in 3.1: whether the Viewer opens Markdown as its Preview or its source; Preview at first"),
        Expected(
            path: ["**", "viewSizes", "viewerPreview"], kind: .added, reads: .bool(true),
            reason: "added in 3.1: a pane's own Preview or source, as the app's"),
        Expected(
            path: ["**", "viewSizes", "viewerText"], kind: .added,
            reads: .object(["fontSize": .number(15), "wrapLines": .bool(false), "lineNumbers": .bool(false)]),
            reason: "added in 3.3: a pane's own text size, Wrap Lines and Line Numbers, the app's where the file has "
                + "none (this file's app's: 15 pt, neither)"),
        Expected(
            path: ["**", "viewerFilmstrip", "side"], kind: .added, reads: .string("bottom"),
            reason:
                "added in 3.1: the side the Viewer's filmstrip runs along, the app's and each pane's; below at first"),
        Expected(
            path: ["**", "viewer", "filmstrip", "side"], kind: .added, reads: .string("bottom"),
            reason: "added in 3.1: a folder's or tab view keeping the Viewer's filmstrip keeps its side; below at first"
        ),
        Expected(
            path: ["preferences", "zoomPercent"], kind: .vanished,
            reason: "not a 3.0.0 setting: a name its golden's input gave, which 3.0.0 kept as a later version's and so "
                + "does this version, writing it back as it was"),
        Expected(
            path: ["preferences", "searchSkipGitIgnored"], kind: .vanished,
            reason: "not a 3.0.0 setting: a name its golden's input gave, kept as zoomPercent is"),
        Expected(
            path: ["**", "filters", "chosen", "rating"], kind: .changed,
            reads: .array([.string("rating:exact-5"), .string("rating:exact-4")]),
            reason: "Rating filters now match exact stars: 3.0.0's threshold rating:4 (★★★★ or More) expands once "
                + "to ★★★★★ and ★★★★ so restored views show the same pictures"),
        Expected(
            path: ["**", "filters", "chosen", "rating", "*"], kind: .changed,
            reads: .string("rating:exact-5"),
            reason: "Rating filters now match exact stars: 3.0.0's rating:5 migrates to rating:exact-5"),
    ]

    /// Every difference between `wrote` and `reads`, from `path` down: objects key by key, lists item by item.
    static func differences(_ wrote: JSONNode?, _ reads: JSONNode?, at path: [String] = []) -> [Difference] {
        switch (wrote, reads) {
        case (nil, nil): return []
        case (let wrote?, nil): return [Difference(path: path, kind: .vanished, wrote: wrote)]
        case (nil, let reads?): return [Difference(path: path, kind: .added, reads: reads)]
        case (.object(let before)?, .object(let after)?):
            return Set(before.keys).union(after.keys).sorted().flatMap { key in
                differences(before[key], after[key], at: path + [key])
            }
        case (.array(let before)?, .array(let after)?) where before.count == after.count:
            return zip(before, after).flatMap { differences($0, $1, at: path + ["*"]) }
        case (let wrote?, let reads?):
            return wrote == reads ? [] : [Difference(path: path, kind: .changed, wrote: wrote, reads: reads)]
        }
    }

    /// The differences no entry of `expected` accounts for, with those it does marked used.
    static func unexpected(_ found: [Difference], used: inout Set<Int>) -> [Difference] {
        found.filter { difference in
            guard let index = expected.firstIndex(where: { $0.matches(difference) }) else { return true }
            used.insert(index)
            return false
        }
    }

    /// `Tests/Recorded/3.0.0/<name>`, found from this file by walking up its folders.
    static func recorded(_ name: String, in filePath: String = #filePath) throws -> Data {
        var folder = URL(fileURLWithPath: filePath).deletingLastPathComponent()
        while folder.path != "/" {
            let candidate = folder.appendingPathComponent("Recorded/3.0.0/\(name)")
            if FileManager.default.fileExists(atPath: candidate.path) { return try Data(contentsOf: candidate) }
            folder.deleteLastPathComponent()
        }
        throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: name])
    }

    /// An app-state.json as 3.0.0 wrote it, read as the app reads it at launch and written back as the app writes it.
    /// What the file held that this version doesn't know is not read, though it is written back: it is reported too.
    static func readBack(_ text: Data, theme: ThemePreference) throws -> (written: JSONNode, unknown: [Difference]) {
        let state = try AppStateReader.read(data: text, defaults: .defaults(theme: theme))
        let unknown =
            state.unknown.keys.map { Difference(path: [$0], kind: .vanished, wrote: state.unknown[$0]) }
            + state.unknownPreferences.keys.map {
                Difference(path: ["preferences", $0], kind: .vanished, wrote: state.unknownPreferences[$0])
            }
        return (try JSONNode.parse(Data(try AppStateJSON.serialize(state).utf8)), unknown)
    }

    @Test func everySettingThat300WritesIsReadBackAsItWasWritten() throws {
        var used = Set<Int>()
        var lost: [String] = []
        func check(_ name: String, _ text: Data, theme: ThemePreference) throws {
            let wrote = try JSONNode.parse(text)
            let (written, unknown) = try Self.readBack(text, theme: theme)
            for difference in Self.unexpected(unknown + Self.differences(wrote, written), used: &used) {
                lost.append("\(name): \(difference)")
            }
        }

        try check("every-setting.app-state.json", try Self.recorded("every-setting.app-state.json"), theme: .auto)
        let cases = try JSONNode.parse(try Self.recorded("app-state-cases.json")).array ?? []
        #expect(cases.count == 130)
        for item in cases {
            let name = item["name"]?.string ?? "?"
            let theme = item["defaultTheme"]?.string.flatMap(ThemePreference.init(rawValue:)) ?? .auto
            try check(name, try JSONEncoder().encode(try #require(item["file"])), theme: theme)
        }

        #expect(
            lost.isEmpty, "\(lost.count) settings 3.0.0 wrote are read differently:\n\(lost.joined(separator: "\n"))")
        // Each difference meant is met, so none of them stands for a setting no longer there.
        let unused = Self.expected.indices.filter { !used.contains($0) }.map { Self.expected[$0].path }
        #expect(unused.isEmpty, "differences listed that no file has: \(unused)")
    }

    // The file with every setting has each preference away from this version's default, so reading it back as it was
    // written can't be a default read as a default. Leave the Viewer when going to another folder is on in it, which
    // 3.1 made the default; the other files have it off, as 3.0.0 started. Its preview views fold sidecars, which both
    // now do at first.
    @Test func theFileWithEverySettingHasEachAwayFromItsDefault() throws {
        let wrote = try JSONNode.parse(try Self.recorded("every-setting.app-state.json"))["preferences"]?.object ?? [:]
        let defaults = try JSONNode.of(AppPreferences.defaults()).object ?? [:]
        let atDefault = PreferenceKey.allCases.map(\.rawValue).filter { wrote[$0] == defaults[$0] }
        #expect(atDefault == ["previewSidecars", "leavesViewerInAnotherFolder"])
        let missing = PreferenceKey.allCases.map(\.rawValue).filter { wrote[$0] == nil }
        #expect(
            missing == [
                "viewerZoomPhysicalPixels", "viewerShowsHDR", "viewerAutoAdjust", "autoCalculateFolderSizesAlways",
                "newWindowsOpenIn", "newWindowsFolder", "lastRunVersion",
            ]
        )
    }

    @Test func everyFolderViewThat300WritesIsReadBackAsItWasWritten() throws {
        let cases = try JSONNode.parse(try Self.recorded("folder-views-cases.json")).array ?? []
        #expect(cases.count == 13)
        var lost: [String] = []
        for item in cases {
            let name = item["name"]?.string ?? "?"
            let wrote = try #require(item["file"])
            let views = try FolderViews.read(try JSONEncoder().encode(wrote))
            let written = try JSONNode.parse(Data(try views.serialize().utf8))
            var used = Set<Int>()
            for difference in Self.unexpected(Self.differences(wrote, written), used: &used) {
                lost.append("\(name): \(difference)")
            }
        }
        #expect(
            lost.isEmpty,
            "\(lost.count) folder view settings 3.0.0 wrote are read differently:\n\(lost.joined(separator: "\n"))")
    }
}
