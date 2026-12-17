import Foundation

/// What a text's Preview shows it as, beside its source: Markdown drawn as a document, an HTML page as a browser draws
/// it, an SVG drawing as its picture, a CSV or TSV file as a table, JSON as a tree to open and close. A text of any other
/// kind has no Preview.
public enum TextPreview: Equatable, Sendable {
    case markdown
    case webPage
    case svg
    /// The character between fields: a comma, a tab or a bar; nil where it is told from the text (`DelimitedText`).
    case table(separator: Character?)
    /// `lines`: JSON Lines, a value on each line, shown as a list of them.
    case tree(lines: Bool)

    /// The Preview of a text in `language` named `fileName`: the language says which, and for HTML and XML the name
    /// too, as a template (Vue, Handlebars, Jinja) is no page a browser shows, and an XML file is a drawing only as an
    /// SVG. A language chosen by hand goes by the same rule.
    public static func of(language: TextLanguage, fileName: String) -> TextPreview? {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch language.id {
        case "markdown": return .markdown
        case "html": return pageExtensions.contains(ext) ? .webPage : nil
        case "xml": return ext == "svg" ? .svg : nil
        case "csv":
            return switch ext {
            case "tsv", "tab": .table(separator: "\t")
            case "psv": .table(separator: "|")
            default: .table(separator: nil)
            }
        case "json": return .tree(lines: ext == "jsonl" || ext == "ndjson")
        default: return nil
        }
    }

    /// The names of HTML that a browser shows as a page.
    static let pageExtensions: Set<String> = ["html", "htm", "xhtml", "shtml"]
}
