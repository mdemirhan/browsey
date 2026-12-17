import AppKit

/// The HTML a Markdown file holds, as READMEs write it, read as a browser shows it rather than as written: a tag of an
/// HTML element is left out, and the few that style text (`<b>`, `<kbd>`, `<sup>`, `<a href>`, `<h1>`…) style the text
/// they hold; `<br>` breaks the line, a block element (`<p>`, `<div>`, `<details>`…) starts a paragraph, and `<img>` is
/// a picture, at the size it gives. Comments, and `<script>` and `<style>` with what they hold, show nothing. A tag
/// of no HTML element, such as `Vec<String>` written outside code, stays as written. Not a browser: what a README
/// needs, no more.
enum MarkdownHTML {
    struct Picture: Equatable {
        /// Where `src` points, read from the Markdown file's folder; nil when it can't be told.
        let url: URL?
        let alt: String
        /// The `width` and `height` given, in points; either may be missing.
        let width: CGFloat?
        let height: CGFloat?

        /// The size to show `picture` at: as given, the side not given in the picture's proportions.
        func size(of picture: NSSize) -> NSSize {
            switch (width, height) {
            case (let width?, let height?): NSSize(width: width, height: height)
            case (let width?, nil): NSSize(width: width, height: width * picture.height / max(picture.width, 1))
            case (nil, let height?): NSSize(width: height * picture.width / max(picture.height, 1), height: height)
            case (nil, nil): picture
            }
        }
    }

    /// An element that styles the text it holds, open around it: its name in lowercase, and for `<a href>`, where it
    /// leads.
    struct Tag: Equatable {
        let name: String
        var link: URL?
    }

    enum Part: Equatable {
        /// Text, in the tags open around it, the outermost first.
        case text(String, [Tag])
        case picture(Picture, [Tag])
        /// A block element starts or ends here.
        case paragraphBreak
    }

    /// The elements whose tags style the text they hold.
    static let styling: Set<String> = [
        "a", "b", "strong", "i", "em", "code", "kbd", "samp", "tt", "s", "del", "strike", "u", "ins", "sup", "sub",
        "mark", "h1", "h2", "h3", "h4", "h5", "h6", "summary",
    ]
    /// The elements that start a paragraph of their own.
    private static let blocks: Set<String> = [
        "address", "article", "aside", "blockquote", "center", "dd", "details", "dialog", "div", "dl", "dt",
        "fieldset", "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "li",
        "main", "nav", "ol", "p", "pre", "section", "summary", "table", "tr", "ul",
    ]
    /// Every HTML element's name: a tag of one of these is left out; any other tag is text.
    private static let elements: Set<String> = blocks.union(styling).union(
        """
        abbr area audio b base bdi bdo big body br button canvas caption cite col colgroup data datalist del dfn
        embed font frame frameset head html iframe img input label legend link map menu meta meter noscript object
        optgroup option output param picture progress q rp rt ruby script select small source span style svg tbody
        td template textarea tfoot th thead time title track var video wbr
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// A comment (to its end, or the HTML's), or a tag: `/` for a closing one, the name, the attributes. The name ends
    /// at a space, `/` or `>`, so `Result<A, B>` is no `<a>`.
    nonisolated(unsafe) private static let token =
        #/<!--.*?(?:-->|$)|<(/?)([A-Za-z][A-Za-z0-9-]*)(?=[\s/>])((?:[^>"']|"[^"]*"|'[^']*')*)>/#
        .dotMatchesNewlines()
    nonisolated(unsafe) private static let attribute =
        /([A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))/
    nonisolated(unsafe) private static let centered = /\balign\s*=\s*["']?center\b|<center\b/.ignoresCase()

    /// `html` as its text and pictures, each in the tags open around it, from those `open` holds; `open` is left with
    /// the tags still open at its end, for the HTML after it in the same paragraph. A closing tag closes the tags
    /// opened inside it too. Spaces in a row are one, as a browser shows them, and none starts or ends a paragraph.
    /// `file`: the Markdown file's own address, which a picture's or a link's relative path is read from.
    nonisolated static func parts(of html: String, file: URL?, open: inout [Tag]) -> [Part] {
        var parts: [Part] = []
        var hidden = 0
        func add(_ text: String, asWritten: Bool = false) {
            guard hidden == 0 else { return }
            var words = asWritten ? text : text.replacing(/\s+/, with: " ")
            // Spaces in a row are one across tags too, and none follows a line break.
            if words.hasPrefix(" "), case .text(let before, _)? = parts.last,
                before.hasSuffix(" ") || before.hasSuffix("\u{2028}")
            {
                words.removeFirst()
            }
            if words.isEmpty { return }
            if case .text(let before, let tags)? = parts.last, tags == open {
                parts[parts.count - 1] = .text(before + words, tags)
            } else {
                parts.append(.text(words, open))
            }
        }
        var start = html.startIndex
        for match in html.matches(of: token) {
            add(decoded(String(html[start..<match.range.lowerBound])))
            start = match.range.upperBound
            guard let name = match.output.2?.lowercased() else { continue }  // a comment
            guard elements.contains(name) else {
                add(String(match.output.0))
                continue
            }
            let closing = match.output.1?.isEmpty == false
            let tag = String(match.output.0)
            switch name {
            case "script", "style":
                hidden = closing ? max(hidden - 1, 0) : hidden + 1
            case "img" where hidden == 0:
                parts.append(.picture(picture(tag, file: file), open))
            case "br" where hidden == 0:
                add("\u{2028}", asWritten: true)
            default:
                if blocks.contains(name), hidden == 0 { parts.append(.paragraphBreak) }
                if name == "td" || name == "th", !closing { add(" ") }
                if name == "hr", hidden == 0 {
                    parts.append(.text(String(repeating: "─", count: 24), []))
                    parts.append(.paragraphBreak)
                }
                if closing {
                    if let index = open.lastIndex(where: { $0.name == name }) { open.removeSubrange(index...) }
                } else if styling.contains(name) {
                    let href = name == "a" ? attributes(of: tag)["href"] : nil
                    open.append(Tag(name: name, link: href.flatMap { address($0, file: file)?.absoluteURL }))
                }
            }
        }
        add(decoded(String(html[start...])))
        return trimmed(parts)
    }

    /// `parts` with no space at a paragraph's start or end, no empty paragraph, and no break at the start or end.
    private nonisolated static func trimmed(_ parts: [Part]) -> [Part] {
        var result: [Part] = []
        func dropTrailingSpace() {
            guard case .text(let text, let tags)? = result.last, text.hasSuffix(" ") else { return }
            result.removeLast()
            if text.count > 1 { result.append(.text(String(text.dropLast()), tags)) }
        }
        for part in parts {
            switch part {
            case .paragraphBreak:
                dropTrailingSpace()
                if let last = result.last, last != .paragraphBreak { result.append(part) }
            case .text(let text, let tags)
            where text.hasPrefix(" ") && (result.last ?? .paragraphBreak) == .paragraphBreak:
                if text.count > 1 { result.append(.text(String(text.dropFirst()), tags)) }
            default:
                result.append(part)
            }
        }
        dropTrailingSpace()
        if result.last == .paragraphBreak { result.removeLast() }
        return result
    }

    /// Whether `html` holds a block element's tag (`<p>`, `<li>`…), which starts a line of its own.
    nonisolated static func startsParagraph(_ html: String) -> Bool {
        html.matches(of: token).contains { $0.output.2.map { blocks.contains($0.lowercased()) } ?? false }
    }

    /// Whether the HTML centers what it holds (`align="center"`, `<center>`).
    nonisolated static func isCentered(_ html: String) -> Bool {
        html.contains(centered)
    }

    private nonisolated static func attributes(of tag: String) -> [String: String] {
        var values: [String: String] = [:]
        for match in tag.matches(of: attribute) {
            let value = match.output.2 ?? match.output.3 ?? match.output.4 ?? ""
            values[match.output.1.lowercased()] = decoded(String(value))
        }
        return values
    }

    /// Where `source` points, read from the Markdown file's folder.
    private nonisolated static func address(_ source: String, file: URL?) -> URL? {
        guard !source.isEmpty else { return nil }
        return URL(string: source, relativeTo: file)
            ?? source.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed).flatMap {
                URL(string: $0, relativeTo: file)
            }
    }

    private nonisolated static func picture(_ tag: String, file: URL?) -> Picture {
        let values = attributes(of: tag)
        // A size in pixels only: "50%" says nothing of points.
        func points(_ name: String) -> CGFloat? {
            values[name].flatMap { Double($0.hasSuffix("px") ? String($0.dropLast(2)) : $0) }.map { CGFloat($0) }
                .flatMap { $0 > 0 ? $0 : nil }
        }
        return Picture(
            url: address(values["src"] ?? "", file: file).map {
                $0.isFileURL ? $0.absoluteURL.standardizedFileURL : $0.absoluteURL
            }, alt: values["alt"] ?? "", width: points("width"),
            height: points("height"))
    }

    /// The few entities written in a README's HTML.
    private nonisolated static func decoded(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&copy;", with: "©")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
