import BrowseyFoundation
import Foundation

/// Where a link clicked in Markdown's Preview leads. The Markdown is read with the file's own address as its base, so a
/// relative path is a file next to it, and `#name` one of its headings.
enum MarkdownLink: Equatable, Sendable {
    /// A place in the file shown: one of its headings, by the name GitHub gives it (`#getting-started`), or its top
    /// for nil (a link to the file itself).
    case heading(String?)
    /// A file or a folder on the disk, and the heading of the file to show, if the link names one.
    case disk(path: DiskPath, heading: String?)
    /// A web page, an email address, or anything else the system opens.
    case other(URL)

    /// What `link` leads to, the `.link` value of the Preview's text (a URL, or a string the text was given); nil for
    /// one that names nothing that can be opened. `shown`: the path of the file the Preview is drawn from.
    static func target(of link: Any, shown: DiskPath?) -> MarkdownLink? {
        let url: URL? =
            switch link {
            case let url as URL: url
            case let string as String: URL(string: string)
            default: nil
            }
        guard let url = url?.absoluteURL else { return nil }
        guard url.isFileURL else { return url.scheme == nil ? nil : .other(url) }
        // Its "." and ".." were resolved against the file's address; `standardizedFileURL` would also take
        // "/private" off the front, which names another path than the file's own.
        guard let path = DiskPath(urlSpelling: url), !path.string.isEmpty else { return nil }
        let heading = url.fragment(percentEncoded: false).flatMap { $0.isEmpty ? nil : $0 }
        if let shown, path == shown { return .heading(heading) }
        return .disk(path: path, heading: heading)
    }

    /// The line of `markdown` (from 1) its heading named `name` starts on: the name GitHub gives a heading, its text in
    /// lowercase with spaces as hyphens and punctuation left out, a second heading of the same text named with "-1"
    /// after it, a third "-2". A name in another case finds it too. Where no heading has the name, the line of an HTML
    /// tag with it as its `id` or `name` (`<a name="setup"></a>`); nil when none has.
    static func headingLine(_ name: String, in markdown: String) -> Int? {
        let wanted = name.lowercased()
        guard let parsed = parsed(markdown) else { return nil }
        if let line = headings(in: parsed).first(where: { $0.name == name || $0.name == wanted })?.line {
            return line
        }
        // The value whole, in its quotes or up to where an unquoted one ends: `id="setup-2"` isn't "setup".
        let quoted = NSRegularExpression.escapedPattern(for: name)
        guard
            let anchor =
                (try? Regex(
                    #"<[^<>]*\s(?:id|name)\s*=\s*(?:""# + quoted + #""|'"# + quoted + #"'|"# + quoted + #"(?=[\s/>]))"#))?
                .ignoresCase()
        else {
            return nil
        }
        // In the HTML only, not in code or text that shows a tag; a tag may go over several lines.
        for run in parsed.runs {
            guard let intent = run.inlinePresentationIntent, !intent.isDisjoint(with: [.inlineHTML, .blockHTML]),
                let start = run.markdownSourcePosition?.startLine
            else { continue }
            let html = String(parsed[run.range].characters)
            guard let found = html.firstMatch(of: anchor) else { continue }
            return start + html[..<found.range.lowerBound].count { $0.isNewline }
        }
        return nil
    }

    private static func parsed(_ markdown: String) -> AttributedString? {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false, interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible,
            appliesSourcePositionAttributes: true)
        return try? AttributedString(markdown: markdown, options: options)
    }

    /// Each heading of `markdown` in order: its name, as `headingLine` finds it by, and the line it starts on.
    static func headings(in markdown: String) -> [(name: String, line: Int)] {
        parsed(markdown).map { headings(in: $0) } ?? []
    }

    private static func headings(in parsed: AttributedString) -> [(name: String, line: Int)] {
        // A heading's text is several runs when part of it is code, emphasized or a link; of its HTML, only the text
        // shows (`<img>` none), as GitHub names it.
        var found: [(identity: Int, text: String, line: Int)] = []
        for run in parsed.runs {
            guard
                let header = run.presentationIntent?.components.first(where: {
                    if case .header = $0.kind { true } else { false }
                })
            else { continue }
            var piece = String(parsed[run.range].characters)
            if run.inlinePresentationIntent?.contains(.inlineHTML) == true {
                var open: [MarkdownHTML.Tag] = []
                piece = MarkdownHTML.parts(of: piece, file: nil, open: &open).map { part in
                    if case .text(let text, _) = part { text } else { "" }
                }.joined()
            }
            if let last = found.last, last.identity == header.identity {
                found[found.count - 1].text += piece
            } else {
                found.append((header.identity, piece, run.markdownSourcePosition?.startLine ?? 1))
            }
        }
        var used: [String: Int] = [:]
        return found.map { heading in
            let base = slug(heading.text)
            var name = base
            if let count = used[base] {
                name = "\(base)-\(count)"
                used[base] = count + 1
            } else {
                used[base] = 1
            }
            return (name, heading.line)
        }
    }

    /// A heading's text as GitHub names it: in lowercase, each space a hyphen, and only letters, numbers, marks,
    /// hyphens and underscores kept.
    static func slug(_ text: String) -> String {
        var name = String.UnicodeScalarView()
        for scalar in text.lowercased().unicodeScalars {
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                .decimalNumber, .letterNumber, .otherNumber, .nonspacingMark, .spacingMark, .enclosingMark,
                .connectorPunctuation:
                name.append(scalar)
            default:
                if scalar == " " || scalar == "-" { name.append("-") }
            }
        }
        return String(name)
    }
}
