// The tag keys: their places in the table and their rows of the viewer's, the keys they take, the tags they keep,
// where the selection goes after one, and how the palette and Settings → Shortcuts name them
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFoundation

struct TagKeysTests {
    // Seven places, Tag Key 1 to 7, in the Tags group, with ⌃1 to ⌃7 to begin with, and Remove All Tags with ⌃0; an
    // eighth or ninth is no command.
    @Test func theTableHasSevenTagKeysOnControlAndADigit() {
        #expect(TagKeys.slotCommands.count == 7)
        for (index, command) in TagKeys.slotCommands.enumerated() {
            let definition = ShortcutCommands.definition(command)
            #expect(definition.label == "Tag Key \(index + 1)")
            #expect(definition.group == .tags)
            #expect(definition.defaults == ["Ctrl+\(index + 1)"])
            #expect(definition.menuPath == nil)
            #expect(TagKeys.slot(of: command) == index)
        }
        #expect(ShortcutCommands.definition(.removeAllTags).defaults == ["Ctrl+0"])
        #expect(TagKeys.slot(of: .editTags) == nil)
        for name in ["tagKey8", "tagKey9"] {
            #expect(ShortcutCommandID(rawValue: name) == nil)
        }
        #expect(ShortcutGroup.tags.label == "Tags")
    }

    // Each tag key has a row under Viewer, Tag Key 1 in Viewer to Tag Key 5 in Viewer, and Remove All Tags one too,
    // with no key to begin with and no menu item. A viewer's row puts on its slot's tag: it has none of its own.
    @Test func eachTagKeyHasARowInTheViewer() {
        #expect(TagKeys.viewerCommands.count == TagKeys.slotCommands.count)
        for (index, command) in TagKeys.viewerCommands.enumerated() {
            let definition = ShortcutCommands.definition(command)
            #expect(definition.label == "Tag Key \(index + 1) in Viewer")
            #expect(definition.group == .viewer)
            #expect(definition.defaults.isEmpty)
            #expect(definition.menuPath == nil)
            #expect(TagKeys.viewerSlot(of: command) == index)
            #expect(TagKeys.slot(of: command) == nil)
            #expect(TagKeys.slotCommand(of: command) == TagKeys.slotCommands[index])
            #expect(TagKeys.slotCommand(of: TagKeys.slotCommands[index]) == TagKeys.slotCommands[index])
        }
        let remove = ShortcutCommands.definition(.viewerRemoveAllTags)
        #expect(remove.label == "Remove All Tags in Viewer" && remove.group == .viewer && remove.defaults.isEmpty)
        #expect(TagKeys.slotCommand(of: .viewerRemoveAllTags) == nil)
        #expect(TagKeys.viewerSlot(of: .tagKey1) == nil)

        let green = TagKeyTag(name: "Green", color: 2)
        let tags: TagKeyTags = ["tagKey2": green]
        #expect(TagKeys.tag(of: .viewerTagKey2, in: tags) == green)
        #expect(TagKeys.tag(of: .viewerTagKey1, in: tags) == nil)
        #expect(TagKeys.tag(of: .viewerRemoveAllTags, in: tags) == nil)
        // Each tag key's viewer's key, and Remove All Tags', is on its command's row in Settings, not a row of its own.
        #expect(TagKeys.slotCommands.map(TagKeys.viewerCommand) == TagKeys.viewerCommands)
        #expect(TagKeys.viewerCommand(of: .removeAllTags) == .viewerRemoveAllTags)
        #expect(TagKeys.viewerCommand(of: .editTags) == nil && TagKeys.viewerCommand(of: .viewerTagKey1) == nil)
        for command in TagKeys.viewerCommands + [.viewerRemoveAllTags] {
            #expect(TagKeys.isShownOnItsCommandsRow(command))
        }
        #expect(!TagKeys.isShownOnItsCommandsRow(.tagKey1) && !TagKeys.isShownOnItsCommandsRow(.viewerZoom))
        #expect(TagKeys.names(tags) == [.tagKey2: "Green", .viewerTagKey2: "Green"])
    }

    // A viewer's row takes what the viewer's commands take: a letter or a digit on its own, with ⇧ or not, and a key
    // with ⌥, ⌃ or ⌘. A letter the viewer uses already is another command's; what the Tags rows refuse beyond a
    // letter, the viewer's rows refuse too.
    @Test func aViewerRowTakesALetterOnItsOwn() {
        let none = ShortcutCommands.defaultBindings
        for command in TagKeys.viewerCommands + [.viewerRemoveAllTags] {
            for key in ["G", "1", "Shift+G", "Option+G", "Ctrl+G", "Cmd+Shift+J"] {
                #expect(ShortcutCommands.checkAssignment(none, command, key) == .ok, "\(command): \(key)")
            }
        }
        // The Tags rows refuse the letter on its own.
        #expect(ShortcutCommands.checkAssignment(none, .tagKey1, "G") == .refused(.needsCommandOrControl))
        // The viewer's letters are taken, by the command that has them.
        let taken: [(String, ShortcutCommandID)] = [
            ("Z", .viewerZoom), ("D", .viewerZoomToFace), ("Shift+Z", .viewerZoomToFace),
            ("Shift+D", .viewerZoomToPreviousFace), ("J", .viewerRawPreview), ("H", .viewerHistogram),
            ("E", .viewerExposureWarnings), ("I", .viewerInfo), ("C", .viewerCompare), ("S", .viewerMakeSelect),
            ("Shift+S", .viewerSwapCompare), ("F", .viewerFilmstrip), ("R", .viewerRotateRight),
            ("Shift+R", .viewerRotateLeft), ("Right", .nextViewerFile), ("Shift+Right", .viewerExtendSelectionRight),
            ("Shift+Left", .viewerExtendSelectionLeft),
        ]
        for (key, other) in taken {
            #expect(ShortcutCommands.checkAssignment(none, .viewerTagKey1, key) == .conflict(other), "\(key)")
        }
        // As for the Tags rows: Space and ↑ are refused, macOS's and the fixed keys stay theirs, and a key another
        // command has is a conflict.
        #expect(ShortcutCommands.checkAssignment(none, .viewerTagKey1, "Space") == .refused(.needsCommandOrControl))
        #expect(ShortcutCommands.checkAssignment(none, .viewerTagKey1, "Up") == .refused(.needsModifier))
        #expect(ShortcutCommands.checkAssignment(none, .viewerTagKey1, "Cmd+Q") == .refused(.fixedCommand(.quit)))
        #expect(ShortcutCommands.checkAssignment(none, .viewerTagKey1, "Cmd+Tab") == .refused(.macOS))
        #expect(ShortcutCommands.checkAssignment(none, .viewerTagKey1, "Cmd+T") == .conflict(.newTab))
        for key in ["Space", "Up", "Cmd+Q", "Cmd+Tab", "Cmd+T"] {
            #expect(
                ShortcutCommands.checkAssignment(none, .viewerTagKey1, key)
                    == ShortcutCommands.checkAssignment(none, .tagKey1, key), "\(key)")
        }
        #expect(
            ShortcutSettingsText.refusal(.needsModifier, "Up", for: .viewerTagKey1)
                == "The viewer moves within a file with \(ShortcutLabels.format("Up")). Add ⌘, ⌃ or ⌥ to use it as a "
                + "shortcut.")

        // Saved: a letter is the viewer's alone, so the list still filters by it; a key with ⌥ is the window's, which
        // runs nothing with it in the list. A key saved for a tag key past the seventh is dropped.
        let resolved = ShortcutCommands.resolve([
            "viewerTagKey1": ["G"], "viewerRemoveAllTags": ["X"], "viewerTagKey2": ["Option+P"],
            "tagKey8": ["Option+8"],
        ])
        #expect(resolved.command(pressed: "G") == nil)
        #expect(resolved.viewerCommand(pressed: "G") == .viewerTagKey1)
        #expect(resolved.viewerCommand(pressed: "X") == .viewerRemoveAllTags)
        #expect(resolved.command(pressed: "Option+P") == .viewerTagKey2)
        #expect(resolved.viewerCommand(pressed: "Option+8") == nil)
        #expect(ShortcutCommands.sanitizeOverrides(.object(["tagKey8": .array([.string("Option+8")])])).isEmpty)

        // + on its own, which Settings records from ⇧=, is what ⇧= pressed runs, as ⌘⇧= runs ⌘+'s command.
        let plus = ShortcutCommands.resolve(["viewerTagKey3": ["+"]])
        #expect(plus.viewerCommand(pressed: "Plus") == .viewerTagKey3)
        #expect(plus.viewerCommand(pressed: "Shift+=") == .viewerTagKey3)
        #expect(plus.viewerCommand(pressed: "=") == nil)

        // On French layouts, Control on the 4 key sends "'" (Digit4) and on French-PC the 6 key sends "-" (Digit6):
        // an explicit punctuation binding wins, and otherwise Control-digit reaches Tag Key 4 and Tag Key 6.
        let frenchFour = ShortcutKeyEvent(key: "'", code: "Digit4", ctrlKey: true)
        let frenchPCSix = ShortcutKeyEvent(key: "-", code: "Digit6", ctrlKey: true)
        #expect(ShortcutCommands.defaultResolved.command(for: frenchFour) == .tagKey4)
        #expect(ShortcutCommands.defaultResolved.command(for: frenchPCSix) == .tagKey6)
        #expect(ShortcutCommands.defaultResolved.viewerCommand(for: frenchFour) == .tagKey4)
        #expect(ShortcutCommands.defaultResolved.viewerCommand(for: frenchPCSix) == .tagKey6)
        let explicitQuote = ShortcutCommands.resolve(["newTab": ["Ctrl+'"]])
        #expect(explicitQuote.command(for: frenchFour) == .newTab)
        #expect(explicitQuote.viewerCommand(for: frenchFour) == .newTab)
        #expect(explicitQuote.command(for: frenchPCSix) == .tagKey6)
    }

    // ⌥ and a letter or a digit is enough of a key for every command; a key on its own, or with ⇧ alone, is refused
    // outside the viewer, as typing filters the list.
    @Test func aTagKeyTakesOptionWithALetterOrADigit() {
        let none = ShortcutCommands.defaultBindings
        for key in ["Option+G", "Option+7", "Option+Shift+P", "Option+;", "Ctrl+G", "Cmd+Option+J"] {
            #expect(ShortcutCommands.checkAssignment(none, .tagKey1, key) == .ok, "\(key)")
        }
        #expect(ShortcutCommands.checkAssignment(none, .newTab, "Option+G") == .ok)
        for key in ["G", "1", "Shift+G", "Space"] {
            #expect(
                ShortcutCommands.checkAssignment(none, .tagKey1, key) == .refused(.needsCommandOrControl), "\(key)")
        }
        #expect(ShortcutCommands.refusal(for: "Option+G") == nil)
        // What macOS or the fixed commands keep stays refused.
        #expect(ShortcutCommands.checkAssignment(none, .tagKey1, "Cmd+Q") == .refused(.fixedCommand(.quit)))
        // A key another command has is a conflict, as for any command.
        #expect(ShortcutCommands.checkAssignment(none, .tagKey1, "Cmd+T") == .conflict(.newTab))
    }

    // Saved, ⌥ and a letter is kept for tag keys and for other commands alike.
    @Test func savedOptionKeysAreKeptAcrossCommands() {
        let resolved = ShortcutCommands.resolve(["tagKey3": ["Option+P"], "goBack": ["Option+B"]])
        #expect(resolved.bindings[.tagKey3] == ["Option+P"])
        #expect(resolved.command(pressed: "Option+P") == .tagKey3)
        #expect(resolved.bindings[.goBack] == ["Option+B"])
        #expect(resolved.command(pressed: "Option+B") == .goBack)
    }

    // Settings says why a plain letter is refused, uniformly across commands.
    @Test func settingsSaysWhatATagKeyNeeds() {
        #expect(
            ShortcutSettingsText.refusal(.needsCommandOrControl, "G", for: .tagKey1)
                == "Typing G in the list filters it. Add ⌘, ⌃ or ⌥ to use it as a shortcut.")
        #expect(
            ShortcutSettingsText.refusal(.needsCommandOrControl, "G", for: .newTab)
                == "Typing G in the list filters it. Add ⌘, ⌃ or ⌥ to use it as a shortcut.")
        #expect(
            ShortcutSettingsText.refusal(.needsCommandOrControl, "Space", for: .tagKey2)
                == "Only Quick Look or Open in Viewer can have Space on its own. Add ⌘, ⌃ or ⌥ to use it for Tag Key 2."
        )
        #expect(ShortcutSettingsText.groupNote(.tags) == ShortcutSettingsText.tagsGroupNote)
        #expect(ShortcutSettingsText.groupNote(.standard) == ShortcutSettingsText.standardGroupNote)
        #expect(ShortcutSettingsText.groupNote(.files) == nil)
    }

    // The search of Settings → Shortcuts finds a tag key by its tag, on one row with its key in the viewer: the
    // viewer's keys of the tag keys and Remove All Tags are no rows of their own, and are found on their command's.
    @Test func settingsFindsATagKeyByItsTag() {
        var model = ShortcutSettingsModel(overrides: ["viewerTagKey2": ["P"], "viewerRemoveAllTags": ["0"]])
        model.tagNames = TagKeys.names(["tagKey4": TagKeyTag(name: "Portfolio", color: 0)])
        model.query = "portf"
        #expect(model.groups.map(\.group) == [.tags])
        #expect(model.groups.map { $0.commands.map(\.id) } == [[.tagKey4]])
        model.query = "tag key"
        // The seven, and the Viewer's Show Next File After a Tag Key, which names them.
        #expect(model.groups.first { $0.group == .tags }?.commands.count == 7)
        #expect(model.groups.first { $0.group == .viewer }?.commands.map(\.id) == [.viewerNextAfterTagKey])
        #expect(model.groups.count == 2)
        model.query = "in viewer"
        #expect(
            model.groups.first { $0.group == .tags }?.commands.map(\.id) == [.removeAllTags] + TagKeys.slotCommands)
        model.query = ""
        let all = model.groups.flatMap { $0.commands.map(\.id) }
        #expect(!all.contains { TagKeys.isShownOnItsCommandsRow($0) })
        #expect(
            model.groups.first { $0.group == .tags }?.commands.map(\.id) == [.editTags, .removeAllTags]
                + TagKeys.slotCommands)
        // A viewer's key is found by its keys on its command's row.
        model.keyQuery = .shortcut("P")
        #expect(model.groups.map { $0.commands.map(\.id) } == [[.tagKey2]])
        model.keyQuery = .shortcut("0")
        #expect(model.groups.map { $0.commands.map(\.id) } == [[.removeAllTags]])
    }

    // A tag key is kept by its command with its name and color; what isn't a tag key (an eighth or ninth, as there are
    // seven, or a viewer's row, which has its slot's), has no name or a color that isn't Finder's is dropped or made
    // none.
    @Test func savedTagsAreReadAsTheAppUsesThem() throws {
        let node = try JSONNode.parse(
            Data(
                """
                {"tagKey1": {"name": "Green", "color": 2}, "tagKey2": {"name": "Print"},
                 "tagKey3": {"name": "Odd", "color": 12}, "tagKey4": {"name": "  ", "color": 1},
                 "tagKey5": {"color": 3}, "tagKey6": {"name": "Rejects", "color": 1},
                 "tagKey7": {"name": "Archive", "color": 3},
                 "tagKey8": {"name": "Eighth", "color": 1},
                 "tagKey9": {"name": "Maybe", "color": 4}, "tagKey10": {"name": "Gone", "color": 1},
                 "viewerTagKey1": {"name": "Viewer", "color": 2}}
                """.utf8))
        #expect(
            TagKeys.sanitize(node) == [
                "tagKey1": TagKeyTag(name: "Green", color: 2), "tagKey2": TagKeyTag(name: "Print", color: 0),
                "tagKey3": TagKeyTag(name: "Odd", color: 0), "tagKey6": TagKeyTag(name: "Rejects", color: 1),
                "tagKey7": TagKeyTag(name: "Archive", color: 3),
            ])
        #expect(TagKeys.sanitize(.array([])) == [:])
        #expect(TagKeys.sanitize(nil) == [:])
        let read = PreferencesSanitizer.sanitize(
            .object(["tagKeys": node, "selectNextAfterTagKey": .bool(true)]), defaults: .defaults())
        #expect(read.tagKeys[ShortcutCommandID.tagKey2.rawValue] == TagKeyTag(name: "Print", color: 0))
        #expect(read.selectNextAfterTagKey)
        #expect(AppPreferences.defaults().tagKeys.isEmpty)
        #expect(!AppPreferences.defaults().selectNextAfterTagKey)
    }

    // A tag's key in the Tags menus is its first tag key's main key, by its name, case aside; a tag key with no key
    // shows none.
    @Test func eachTagShowsTheKeyOfItsFirstTagKey() {
        let tags: TagKeyTags = [
            "tagKey1": TagKeyTag(name: "Green", color: 2), "tagKey2": TagKeyTag(name: "green", color: 2),
            "tagKey3": TagKeyTag(name: "Print", color: 0), "tagKey4": TagKeyTag(name: "Family", color: 6),
        ]
        var bindings = ShortcutCommands.defaultBindings
        bindings[.tagKey1] = []
        bindings[.tagKey4] = []
        bindings[.tagKey2] = ["Option+2", "Option+Shift+2"]
        bindings[.tagKey3] = ["Option+P"]
        bindings[.tagKey5] = ["Option+5"]
        #expect(TagKeys.shortcuts(tags: tags, bindings: bindings) == ["green": "Option+2", "print": "Option+P"])
    }

    // After a tag key, the item after the last one selected; with none after, the one before the first, when asked.
    @Test func theNextItemIsTheOneAfterTheLastSelected() {
        #expect(TagKeys.nextIndex(selected: [2], count: 5, orBefore: false) == 3)
        #expect(TagKeys.nextIndex(selected: [3, 1], count: 5, orBefore: false) == 4)
        #expect(TagKeys.nextIndex(selected: [4], count: 5, orBefore: false) == nil)
        #expect(TagKeys.nextIndex(selected: [4], count: 5, orBefore: true) == 3)
        #expect(TagKeys.nextIndex(selected: [2, 4], count: 5, orBefore: true) == 1)
        #expect(TagKeys.nextIndex(selected: [0], count: 1, orBefore: true) == nil)
        #expect(TagKeys.nextIndex(selected: [], count: 5, orBefore: true) == nil)
        #expect(TagKeys.nextIndex(selected: [7], count: 5, orBefore: true) == nil)
    }

    // The palette lists a tag key that has a tag by its tag, with its key, and none that has no tag; it runs where
    // Tags… can.
    @Test func thePaletteListsEachTagKeyByItsTag() throws {
        var bindings = ShortcutCommands.defaultBindings
        bindings[.tagKey1] = []
        bindings[.tagKey2] = ["Option+1"]
        bindings[.tagKey5] = []
        let tags: TagKeyTags = [
            "tagKey2": TagKeyTag(name: "Green", color: 2), "tagKey5": TagKeyTag(name: "Print", color: 0),
        ]
        let states = CommandPaletteTests.states()
        let entries = CommandPalette.entries(bindings: bindings, states: states, tagKeys: tags)
        let green = try #require(entries.first { $0.id == "tagKey2" })
        #expect(green.title == "Add Tag: Green")
        #expect(green.keys == ["⌥", "1"])
        #expect(green.group == .tags)
        #expect(green.run == .windowKey(.tagKey2))
        #expect(green.place == nil)
        #expect(green.icon == .tags)
        #expect(!green.help.isEmpty && green.help.count <= 80 && !green.help.hasSuffix("."))
        #expect(entries.first { $0.id == "tagKey5" }?.title == "Add Tag: Print")
        #expect(entries.first { $0.id == "tagKey5" }?.keys == [])
        #expect(!entries.contains { $0.id == "tagKey1" })
        // The viewer's rows aren't listed, with a key or not: the entries above act on the file a viewer shows.
        bindings[.viewerTagKey2] = ["G"]
        bindings[.viewerRemoveAllTags] = ["X"]
        let withViewerKeys = CommandPalette.entries(bindings: bindings, states: states, tagKeys: tags)
        for command in TagKeys.viewerCommands + [.viewerRemoveAllTags] {
            #expect(CommandPalette.run(of: command) == nil)
            #expect(CommandPalette.excludedCommands.contains(command))
            #expect(!withViewerKeys.contains { $0.id == command.rawValue })
        }
        // Tags… and Remove All Tags are under Tags too, as in Settings.
        #expect(
            withViewerKeys.filter { $0.group == .tags }.map(\.id)
                == ["editTags", "removeAllTags", "tagKey2", "tagKey5"])
        #expect(
            CommandPalette.entries(bindings: bindings, states: states).filter { $0.group == .tags }.map(\.id)
                == ["editTags", "removeAllTags"])
        // Dimmed where Remove All Tags is; on where only Tags… is dimmed (a file the viewer shows in place).
        var locked = ApplicationMenuState.initial
        locked.disabledCommands = [.removeAllTags]
        let dimmed = CommandPalette.entries(
            bindings: bindings, states: CommandPaletteTests.states(locked), tagKeys: tags)
        #expect(dimmed.first { $0.id == "tagKey2" }?.enabled == false)
        var viewer = ApplicationMenuState.initial
        viewer.disabledCommands = [.editTags]
        let shown = CommandPalette.entries(
            bindings: bindings, states: CommandPaletteTests.states(viewer), tagKeys: tags)
        #expect(shown.first { $0.id == "tagKey2" }?.enabled == true)
    }

    // Help has a line for each tag key and each of the viewer's rows, shown once it has a key, and the topic says what
    // they do.
    @Test func helpNamesTheTagKeys() {
        for command in TagKeys.slotCommands + TagKeys.viewerCommands + [.viewerRemoveAllTags] {
            #expect(HelpContent.line(of: command) != nil, "\(command)")
        }
        #expect(
            HelpContent.line(of: .viewerTagKey2) == "Add the second tag key’s tag to the items selected in the Viewer")
        #expect(HelpContent.line(of: .viewerRemoveAllTags) == "Take every tag off the items selected in the Viewer")
        var bindings = ShortcutCommands.defaultBindings
        bindings[.tagKey1] = ["Option+1"]
        let display = ShortcutDisplay(
            shortcuts: ResolvedShortcuts(
                bindings: bindings, commandByShortcut: ["Option+1": .tagKey1], shortcutOrder: ["Option+1"]))
        #expect(HelpContent.listShortcuts(display).contains { $0.shortcut == "Option+1" })
        // The defaults have keys, so the list has them from the start.
        #expect(
            HelpContent.listShortcuts().contains { $0.shortcut == "Ctrl+1" && $0.description.contains("tag key") })
        #expect(
            HelpContent.listShortcuts().contains {
                $0.shortcut == "Ctrl+7" && $0.description.contains("seventh tag key")
            })
        #expect(
            HelpContent.listShortcuts().contains {
                $0.shortcut == "Ctrl+0" && $0.description == "Take every tag off the selected items"
            })
        // Photos' row names the seven keys, where they change, and the viewer's own key each can have.
        let rows = HelpContent.topic(.photos).sections.flatMap(\.rows)
        let row = rows.first { $0.label == "Tag keys" }
        #expect(row?.description.hasPrefix("{tagKey1} to {tagKey7} put a tag on") == true)
        #expect(row?.description.contains("Settings → Shortcuts → Tags chooses the tags and their keys") == true)
        #expect(row?.description.contains("a key for the Viewer alone") == true)
    }
}

struct TagKeyDefaultsTests {
    private let english = TestTagColorNames.english
    private let german = TestTagColorNames.german
    private let red = TagKeyTag(name: "Red", color: 6)
    private let picks = TagKeyTag(name: "Picks", color: 2)

    // A slot never chosen nor cleared puts on Finder's color in its place: Red, Orange, Yellow, Green, Blue, Purple,
    // Gray.
    @Test func neverChosenSlotsPutOnFindersSevenColors() {
        let tags = TagKeys.inUse(chosen: [:], cleared: [], colorNames: english)
        #expect(
            TagKeys.slotCommands.map { tags[$0.rawValue]?.name } == [
                "Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Gray",
            ])
        #expect(TagKeys.slotCommands.map { tags[$0.rawValue]?.color } == [6, 7, 5, 2, 4, 3, 1])
        // The app's preferences at first.
        #expect(AppPreferences.defaults().tagKeysInUse(colorNames: english) == tags)
    }

    // The defaults are the colors' own tags, named as macOS names them: on a Mac in German, ⌃1 puts on "Rot", the tag
    // Finder's red is, not a second tag "Red" beside it.
    @Test func theDefaultsAreNamedAsMacOSNamesTheColors() {
        let tags = TagKeys.defaultsInUse(colorNames: german)
        #expect(
            TagKeys.slotCommands.map { tags[$0.rawValue]?.name } == [
                "Rot", "Orange", "Gelb", "Grün", "Blau", "Lila", "Grau",
            ])
        #expect(TagKeys.slotCommands.map { tags[$0.rawValue]?.color } == [6, 7, 5, 2, 4, 3, 1])
        #expect(TagKeys.defaultTag(of: .tagKey1, colorNames: german) == TagKeyTag(name: "Rot", color: 6))
        #expect(TagKeys.defaultTag(of: .viewerTagKey1, colorNames: german) == nil)
        // A color renamed in Finder's settings is the name its default takes.
        var renamed = english
        renamed[6] = "Urgent"
        #expect(TagKeys.defaultTag(of: .tagKey1, colorNames: renamed) == TagKeyTag(name: "Urgent", color: 6))
        // None is changed there, and Restore Defaults saves nothing.
        #expect(!TagKeys.anyChanged(tags, colorNames: german))
        let saved = TagKeys.saved(tags, colorNames: german)
        #expect(saved.chosen.isEmpty && saved.cleared.isEmpty)
        // A slot chosen keeps its tag in any language.
        let chosen = TagKeys.inUse(chosen: ["tagKey1": red], cleared: [], colorNames: german)
        #expect(chosen["tagKey1"] == red && chosen["tagKey2"]?.name == "Orange")
        #expect(TagKeys.isChanged(.tagKey1, in: chosen, colorNames: german))
    }

    // A slot chosen keeps its tag; one set to None stays empty; the others keep their defaults.
    @Test func aChoiceOrNoneIsKeptAndTheRestKeepTheirDefaults() {
        let tags = TagKeys.inUse(chosen: ["tagKey2": picks], cleared: ["tagKey3"], colorNames: english)
        #expect(tags["tagKey1"] == red)
        #expect(tags["tagKey2"] == picks)
        #expect(tags["tagKey3"] == nil)
        #expect(tags["tagKey4"]?.name == "Green" && tags["tagKey5"]?.name == "Blue")
        #expect(tags["tagKey6"]?.name == "Purple" && tags["tagKey7"]?.name == "Gray")
    }

    // What Settings saves gives back the same tags, a slot emptied there saved as None.
    @Test func whatSettingsSavesGivesTheSameTagsBack() {
        var tags = TagKeys.inUse(chosen: [:], cleared: [], colorNames: english)
        tags["tagKey1"] = picks
        tags["tagKey4"] = nil
        let saved = TagKeys.saved(tags, colorNames: english)
        #expect(saved.cleared == ["tagKey4"])
        #expect(TagKeys.inUse(chosen: saved.chosen, cleared: saved.cleared, colorNames: english) == tags)
    }

    // Every slot on its default, as Restore Defaults leaves them, is saved as nothing chosen and nothing set to None.
    // One slot on another tag saves that slot alone: the others, on their defaults, follow the Mac's language when it
    // changes.
    @Test func onlyTheSlotsOffTheirDefaultsAreSaved() {
        let saved = TagKeys.saved(TagKeys.defaultsInUse(colorNames: english), colorNames: english)
        #expect(saved.chosen.isEmpty && saved.cleared.isEmpty)
        var tags = TagKeys.defaultsInUse(colorNames: english)
        tags["tagKey2"] = picks
        tags["tagKey5"] = nil
        let one = TagKeys.saved(tags, colorNames: english)
        #expect(one.chosen == ["tagKey2": picks] && one.cleared == ["tagKey5"])
        // The same file read on a Mac in German: the defaults are German, the choice and the None kept.
        let read = TagKeys.inUse(chosen: one.chosen, cleared: one.cleared, colorNames: german)
        #expect(
            TagKeys.slotCommands.map { read[$0.rawValue]?.name } == [
                "Rot", "Picks", "Gelb", "Grün", nil, "Lila", "Grau",
            ])
    }

    // A tag key is changed while its tag is not its default: another tag, or None. Other commands never are.
    @Test func aTagKeyIsChangedWhileItsTagIsNotItsDefault() {
        let defaults = TagKeys.defaultsInUse(colorNames: english)
        #expect(!TagKeys.anyChanged(defaults, colorNames: english))
        #expect(!TagKeys.slotCommands.contains { TagKeys.isChanged($0, in: defaults, colorNames: english) })
        let tags = TagKeys.inUse(
            chosen: ["tagKey2": picks, "tagKey4": defaults["tagKey4"]!], cleared: ["tagKey3"], colorNames: english)
        #expect(
            TagKeys.slotCommands.map { TagKeys.isChanged($0, in: tags, colorNames: english) } == [
                false, true, true, false, false, false, false,
            ])
        #expect(TagKeys.anyChanged(tags, colorNames: english))
        // The same name in another color is another tag.
        #expect(TagKeys.isChanged(.tagKey1, in: ["tagKey1": TagKeyTag(name: "Red", color: 0)], colorNames: english))
        #expect(!TagKeys.isChanged(.viewerTagKey2, in: tags, colorNames: english))
        #expect(!TagKeys.isChanged(.editTags, in: tags, colorNames: english))
        // English defaults read on a Mac in German are another tag than its defaults.
        #expect(TagKeys.anyChanged(defaults, colorNames: german))
    }

    // The slots saved as None, read: known slots only, once each, in their order.
    @Test func theClearedSlotsAreReadAsTheAppUsesThem() {
        let node = JSONNode.array([.string("tagKey3"), .string("tagKey9"), .string("tagKey1"), .string("tagKey3")])
        #expect(TagKeys.sanitizeCleared(node) == ["tagKey1", "tagKey3"])
        #expect(TagKeys.sanitizeCleared(.string("tagKey1")).isEmpty)
        #expect(TagKeys.sanitizeCleared(nil).isEmpty)
    }
}
