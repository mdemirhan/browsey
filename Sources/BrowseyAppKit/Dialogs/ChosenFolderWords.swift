// What a box that chooses a folder says of what it does there
import BrowseyFoundation
import BrowseyOperations

/// What a Move To box says of what is done in the folder chosen: Move To's, Extract To's and the Aliases and Symbolic Links ones'.
struct ChosenFolderWords: Equatable {
    /// The box's button, which "Create Folder and …" names when a folder typed is made first.
    var button: String
    /// Why nothing is done in the Trash.
    var intoTrash: String
    /// What the button does once it has made the folder: "moves the items".
    var afterCreating: String
    /// What is done with the items in the folder, for the hint: "move", "item", "items", "into".
    var verb: String
    var one: String
    var many: String
    var into: String

    static let move = ChosenFolderWords(
        button: "Move", intoTrash: "Items can\u{2019}t be moved into the Trash.", afterCreating: "moves the items",
        verb: "move", one: "item", many: "items", into: "into")
    static let extract = ChosenFolderWords(
        button: "Extract", intoTrash: "Items can\u{2019}t be extracted into the Trash.",
        afterCreating: "extracts the items", verb: "extract", one: "archive", many: "archives", into: "into")

    /// What the empty list says while a folder typed can be made: "No folders match this path. Press Return twice to
    /// create the folder “test” and move the item into it."
    func makeHint(folder name: String, count: Int) -> String {
        let items = count == 1 ? "the \(one)" : "the \(FormatLocale.count(count)) \(many)"
        return "No folders match this path. Press Return twice to create the folder \u{201C}\(name)\u{201D} and "
            + "\(verb) \(items) \(into) it."
    }
}

/// Which link a Aliases and Symbolic Links command makes in a folder chosen for it.
enum MadeLink: Equatable {
    case alias, symbolicLink, relativeSymbolicLink

    init?(_ command: AppCommand) {
        switch command {
        case .makeAliasIn: self = .alias
        case .makeSymbolicLinkIn: self = .symbolicLink
        case .makeRelativeSymbolicLinkIn: self = .relativeSymbolicLink
        default: return nil
        }
    }

    init?(_ action: ContextMenuActionID) {
        switch action {
        case .makeAliasIn: self = .alias
        case .makeSymbolicLinkIn: self = .symbolicLink
        case .makeRelativeSymbolicLinkIn: self = .relativeSymbolicLink
        default: return nil
        }
    }

    /// The write it starts, whose card and Undo name it.
    var action: WriteOperationAction { self == .alias ? .makeAlias : .makeSymbolicLink }

    var words: ChosenFolderWords {
        switch self {
        case .alias:
            ChosenFolderWords(
                button: "Make Alias", intoTrash: "Aliases can\u{2019}t be made in the Trash.",
                afterCreating: "makes the aliases", verb: "make", one: "alias", many: "aliases", into: "in")
        case .symbolicLink:
            ChosenFolderWords(
                button: "Make Link", intoTrash: "Links can\u{2019}t be made in the Trash.",
                afterCreating: "makes the links", verb: "make", one: "link", many: "links", into: "in")
        case .relativeSymbolicLink:
            ChosenFolderWords(
                button: "Make Relative Link", intoTrash: "Links can\u{2019}t be made in the Trash.",
                afterCreating: "makes the links", verb: "make", one: "relative link", many: "relative links",
                into: "in")
        }
    }

    /// The box's title: "Make Alias of “Report.pdf” In", "Make Symbolic Links to 3 Items In".
    func title(_ paths: [DiskPath]) -> String {
        let one = paths.count == 1
        let (made, joining): (String, String) =
            switch self {
            case .alias: (one ? "Make Alias" : "Make Aliases", "of")
            case .symbolicLink: (one ? "Make Symbolic Link" : "Make Symbolic Links", "to")
            case .relativeSymbolicLink: (one ? "Make Relative Symbolic Link" : "Make Relative Symbolic Links", "to")
            }
        let what =
            one
            ? "\u{201C}\(paths.first?.name ?? "")\u{201D}"
            : "\(FormatLocale.count(paths.count)) Items"
        return "\(made) \(joining) \(what) In"
    }
}
