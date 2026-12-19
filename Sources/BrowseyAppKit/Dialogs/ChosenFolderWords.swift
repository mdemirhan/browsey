// What a box that chooses a folder says of what it does there
import BrowseyFoundation
import BrowseyOperations

/// What a Move To box says of what is done in the folder chosen: Move To's, Extract To's and the Links & Aliases ones'.
struct ChosenFolderWords: Equatable {
    /// The box's button, which "Create Folder and …" names when a folder typed is made first.
    var button: String
    /// Why nothing is done in the Trash.
    var intoTrash: String
    /// What the button does once it has made the folder: "moves the items".
    var afterCreating: String

    static let move = ChosenFolderWords(
        button: "Move", intoTrash: "Items can\u{2019}t be moved into the Trash.", afterCreating: "moves the items")
    static let extract = ChosenFolderWords(
        button: "Extract", intoTrash: "Items can\u{2019}t be extracted into the Trash.",
        afterCreating: "extracts the items")
}

/// Which link a Links & Aliases command makes in a folder chosen for it.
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
                afterCreating: "makes the aliases")
        case .symbolicLink:
            ChosenFolderWords(
                button: "Make Link", intoTrash: "Links can\u{2019}t be made in the Trash.",
                afterCreating: "makes the links")
        case .relativeSymbolicLink:
            ChosenFolderWords(
                button: "Make Relative Link", intoTrash: "Links can\u{2019}t be made in the Trash.",
                afterCreating: "makes the links")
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
