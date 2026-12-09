import AppKit
import BrowseyFoundation

/// A key as `NSMenuItem` takes it: the character and the modifier mask.
struct MenuKeyEquivalent: Equatable {
    var key: String
    var modifiers: NSEvent.ModifierFlags

    /// Whether AppKit's open-menu tracking uses this key itself (Return and Space confirm the highlighted item, Escape
    /// closes the menu, Tab and arrows move around): assigning it as an `NSMenuItem.keyEquivalent` steals the key from
    /// keyboard navigation of the open menu.
    var conflictsWithOpenMenuTracking: Bool {
        guard modifiers.isEmpty else { return false }
        return Self.menuTrackingKeys.contains(key)
    }

    private static let menuTrackingKeys: Set<String> = [
        "\r", " ", "\t", "\u{1b}",
        functionKey(NSUpArrowFunctionKey), functionKey(NSDownArrowFunctionKey),
        functionKey(NSLeftArrowFunctionKey), functionKey(NSRightArrowFunctionKey),
        functionKey(NSHomeFunctionKey), functionKey(NSEndFunctionKey),
        functionKey(NSPageUpFunctionKey), functionKey(NSPageDownFunctionKey),
    ]

    /// Applies this key to `item` unless it would hijack keyboard navigation of an open menu.
    func apply(to item: NSMenuItem) {
        guard !conflictsWithOpenMenuTracking else { return }
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = modifiers
    }

    /// The key equivalent of a shortcut written as "Cmd+Shift+G"; nil for a key a menu cannot listen for ("?").
    static func parse(_ shortcut: String) -> MenuKeyEquivalent? {
        guard let accelerator = Shortcuts.menuAccelerator(shortcut) else { return nil }
        var parts = accelerator.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let name = parts.popLast(), let key = character(for: name) else { return nil }
        var modifiers: NSEvent.ModifierFlags = []
        for part in parts {
            switch part {
            case "Control": modifiers.insert(.control)
            case "Command": modifiers.insert(.command)
            case "Alt": modifiers.insert(.option)
            case "Shift": modifiers.insert(.shift)
            default: return nil
            }
        }
        return MenuKeyEquivalent(key: key, modifiers: modifiers)
    }

    /// The key equivalent of a key as a menu writes it ("⇧⌘S", "→", "Z", "Esc"); nil for one a menu cannot show.
    static func fromLabel(_ label: String) -> MenuKeyEquivalent? {
        let marks: [Character: NSEvent.ModifierFlags] = ["⌃": .control, "⌥": .option, "⇧": .shift, "⌘": .command]
        var modifiers: NSEvent.ModifierFlags = []
        var rest = Substring(label)
        while rest.count > 1, let first = rest.first, let flag = marks[first] {
            modifiers.insert(flag)
            rest = rest.dropFirst()
        }
        guard let last = rest.first, rest.count > 1 || marks[last] == nil,
            let key = character(for: labelNames[String(rest)] ?? String(rest))
        else { return nil }
        return MenuKeyEquivalent(key: key, modifiers: modifiers)
    }

    /// The names of the keys `ShortcutLabels` writes as symbols.
    private static let labelNames: [String: String] = [
        "⌫": "Backspace", "⌦": "Delete", "←": "Left", "→": "Right", "↑": "Up", "↓": "Down", "↩": "Return",
        "Esc": "Escape", "⎋": "Escape", "⇥": "Tab", "↖": "Home", "↘": "End", "⇞": "PageUp", "⇟": "PageDown",
    ]

    private static func functionKey(_ key: Int) -> String {
        String(Character(UnicodeScalar(UInt32(key)) ?? " "))
    }

    private static let namedKeys: [String: String] = [
        "Up": functionKey(NSUpArrowFunctionKey), "Down": functionKey(NSDownArrowFunctionKey),
        "Left": functionKey(NSLeftArrowFunctionKey), "Right": functionKey(NSRightArrowFunctionKey),
        "Home": functionKey(NSHomeFunctionKey), "End": functionKey(NSEndFunctionKey),
        "PageUp": functionKey(NSPageUpFunctionKey), "PageDown": functionKey(NSPageDownFunctionKey),
        // ⌘⌫ is the Backspace character, as Finder's Move to Trash has it; Delete is the forward delete key.
        "Backspace": "\u{8}", "Delete": functionKey(NSDeleteFunctionKey),
        "Return": "\r", "Tab": "\t", "Escape": "\u{1b}", "Space": " ", "Plus": "+",
    ]

    private static func character(for name: String) -> String? {
        if let named = namedKeys[name] { return named }
        if name.count == 1 { return name.lowercased() }
        // F1 to F20.
        if name.hasPrefix("F"), let number = Int(name.dropFirst()), (1...20).contains(number) {
            return functionKey(NSF1FunctionKey + number - 1)
        }
        return nil
    }
}
