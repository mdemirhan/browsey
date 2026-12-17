import Foundation

/// What the inline rename field does with the name in it.
public enum InlineRenameRules {
    public enum Trigger: Sendable { case enter, blur }

    public enum Decision: Equatable, Sendable {
        /// Nothing to rename: the field closes.
        case cancel
        /// The name was refused already: the field stays open to fix it.
        case keepOpen
        /// Hand the name over.
        case submit
    }

    /// What ending an edit does: an unchanged or emptied name means there is nothing to rename; a name already
    /// refused is not sent again until it has been edited (Return keeps the field open, leaving the field gives up).
    /// Unchanged is byte for byte: a name spelled otherwise (an accent composed where it was decomposed) is a change,
    /// which `String`'s `==` would take for none.
    public static func decide(draft: String, original: String, refused: String?, trigger: Trigger) -> Decision {
        if NameKeys.Exact(draft) == NameKeys.Exact(original) || JSText.trimmed(draft).isEmpty { return .cancel }
        if let refused, NameKeys.Exact(draft) == NameKeys.Exact(refused) {
            return trigger == .blur ? .cancel : .keepOpen
        }
        return .submit
    }

    /// The app trims spaces around the typed name before checking it; a name equal to the current one closes the field
    /// with nothing renamed.
    public static func trimmedName(_ typed: String) -> String { JSText.trimmed(typed) }

    /// A name that begins with "." while hidden files are not shown asks first.
    public static func needsDotConfirmation(name: String, hiddenFilesShown: Bool) -> Bool {
        !hiddenFilesShown && name.hasPrefix(".")
    }
}
