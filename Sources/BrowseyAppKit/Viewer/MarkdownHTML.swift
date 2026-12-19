import AppKit

/// The HTML a Markdown file holds, as READMEs write it, read as a browser shows it rather than as written: a tag of an
/// HTML element is left out, and the few that style text (`<b>`, `<kbd>`, `<sup>`, `<a href>`, `<h1>`…) style the text
/// they hold; `<br>` breaks the line, a block element (`<p>`, `<div>`, `<details>`…) starts a paragraph, and `<img>` is
/// a picture, at the size it gives; `<pre>` keeps its spaces and lines, in the code's font. Comments, and `<script>`
/// and `<style>` with what they hold, show nothing. A tag of no HTML element, such as `Vec<String>` written outside
/// code, stays as written. Not a browser: what a README needs, no more.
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
        "mark", "h1", "h2", "h3", "h4", "h5", "h6", "summary", "pre",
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

    /// `html` as its text and pictures, each in the tags open around it, from those `open` holds; `open` is left with
    /// the tags still open at its end, for the HTML after it in the same paragraph. A closing tag closes the tags
    /// opened inside it too. Spaces in a row are one, as a browser shows them, and none starts or ends a paragraph.
    /// `file`: the Markdown file's own address, which a picture's or a link's relative path is read from.
    nonisolated static func parts(of html: String, file: URL?, open: inout [Tag]) -> [Part] {
        var parts: [Part] = []
        // The `<script>` or `<style>` open: nothing shows until its own end.
        var hidden: String?
        func add(_ text: String, asWritten: Bool = false) {
            guard hidden == nil else { return }
            var words = asWritten ? text : text.replacing(/\s+/, with: " ")
            // Spaces in a row are one across tags too, and none follows a line break.
            if !asWritten, words.hasPrefix(" "), case .text(let before, _)? = parts.last,
                before.hasSuffix(" ") || before.hasSuffix("\u{2028}")
            {
                words.removeFirst()
            }
            if words.isEmpty { return }
            // Taken off before it grows, so its text is the only copy and grows in place: a `<pre>` of a thousand `<span>`s
            // is one text.
            if case .text(var before, let tags)? = parts.last, tags == open {
                parts.removeLast()
                before += words
                parts.append(.text(before, tags))
            } else {
                parts.append(.text(words, open))
            }
        }
        var start = html.startIndex
        /// Whether no text has come since a `<pre>`'s opening tag, whose line break a browser leaves out.
        var preStart = false
        /// The text before a tag, or the HTML's end: in a `<pre>` as written, its lines as line breaks, but for the
        /// line break after its opening tag and the space before its closing one (`</code></pre>` too).
        func addText(upTo end: String.Index, closesPre: Bool) {
            let text = decoded(String(html[start..<end]))
            guard isPre(open) else { return add(text) }
            let written = text.replacingOccurrences(of: "\r\n", with: "\n")
            let lines = preStart && written.hasPrefix("\n") ? String(written.dropFirst()) : written
            add(lines.replacingOccurrences(of: "\n", with: "\u{2028}"), asWritten: true)
            guard closesPre else { return }
            // The space may be in several parts, the line break before `</code>` and the one after it.
            while case .text(let last, let tags)? = parts.last, isPre(tags) {
                let kept = String(last.reversed().drop(while: \.isWhitespace).reversed())
                parts.removeLast()
                if !kept.isEmpty {
                    parts.append(.text(kept, tags))
                    break
                }
            }
        }
        for match in html.matches(of: token) {
            let name = match.output.2?.lowercased()
            let closing = match.output.1?.isEmpty == false
            // In a `<script>` or a `<style>` nothing shows, and only its own end is a tag: one written in its code (a
            // `<style>` a script writes) styles nothing.
            if let open = hidden {
                start = match.range.upperBound
                if closing, name == open { hidden = nil }
                continue
            }
            addText(upTo: match.range.lowerBound, closesPre: name == "pre" && closing)
            preStart = (name == "pre" && !closing) || (preStart && match.range.lowerBound == start)
            start = match.range.upperBound
            guard let name else { continue }  // a comment
            guard elements.contains(name) else {
                // Text: in a `<pre>`, as written.
                let written = String(match.output.0)
                if isPre(open) {
                    preStart = false
                    add(
                        written.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(
                            of: "\n", with: "\u{2028}"),
                        asWritten: true)
                } else {
                    add(written)
                }
                continue
            }
            let tag = String(match.output.0)
            switch name {
            case "script", "style":
                if !closing { hidden = name }
            case "img":
                preStart = false
                parts.append(.picture(picture(tag, file: file), open))
            case "br":
                preStart = false
                add("\u{2028}", asWritten: true)
            default:
                if blocks.contains(name) { parts.append(.paragraphBreak) }
                if name == "td" || name == "th", !closing { add(" ") }
                if name == "hr" {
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
        addText(upTo: html.endIndex, closesPre: true)
        return trimmed(parts)
    }

    /// `parts` with no space at a paragraph's start or end, no empty paragraph, and no break at the start or end.
    private nonisolated static func trimmed(_ parts: [Part]) -> [Part] {
        var result: [Part] = []
        func dropTrailingSpace() {
            guard case .text(let text, let tags)? = result.last, text.hasSuffix(" "), !isPre(tags) else { return }
            result.removeLast()
            if text.count > 1 { result.append(.text(String(text.dropLast()), tags)) }
        }
        for part in parts {
            switch part {
            case .paragraphBreak:
                dropTrailingSpace()
                if let last = result.last, last != .paragraphBreak { result.append(part) }
            case .text(let text, let tags)
            where text.hasPrefix(" ") && !isPre(tags) && (result.last ?? .paragraphBreak) == .paragraphBreak:
                if text.count > 1 { result.append(.text(String(text.dropFirst()), tags)) }
            default:
                result.append(part)
            }
        }
        dropTrailingSpace()
        if result.last == .paragraphBreak { result.removeLast() }
        return result
    }

    private nonisolated static func isPre(_ tags: [Tag]) -> Bool {
        tags.contains { $0.name == "pre" }
    }

    /// Whether `html` holds a block element's tag (`<p>`, `<li>`…), which starts a line of its own.
    nonisolated static func startsParagraph(_ html: String) -> Bool {
        html.matches(of: token).contains { $0.output.2.map { blocks.contains($0.lowercased()) } ?? false }
    }

    /// Whether the HTML centers what it holds: a `<center>`, or a block element (`<p>`, `<div>`, `<h1>`…) whose
    /// `align` is `center`. Not a cell's, which centers only its cell, nor a tag in a comment, a script or a style.
    nonisolated static func isCentered(_ html: String) -> Bool {
        var hidden: String?
        for match in html.matches(of: token) {
            guard let name = match.output.2?.lowercased() else { continue }  // a comment
            let closing = match.output.1?.isEmpty == false
            if let open = hidden {
                if closing, name == open { hidden = nil }
                continue
            }
            if name == "script" || name == "style" {
                if !closing { hidden = name }
                continue
            }
            if closing { continue }
            if name == "center" { return true }
            if blocks.contains(name), attributes(of: String(match.output.0))["align"]?.lowercased() == "center" {
                return true
            }
        }
        return false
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
            // One far past any screen (`1e308`, `infinity`) is at most as large as a picture is read.
            values[name].flatMap { Double($0.hasSuffix("px") ? String($0.dropLast(2)) : $0) }
                .flatMap { $0.isFinite && $0 > 0 ? CGFloat(min($0, Double(MarkdownImages.side) * 8)) : nil }
        }
        return Picture(
            url: address(values["src"] ?? "", file: file).map { MarkdownImages.fileAddress($0) ?? $0.absoluteURL },
            alt: values["alt"] ?? "", width: points("width"),
            height: points("height"))
    }

    /// The entities written in a README's HTML: a character by its number (`&#8212;`, `&#x2014;`), and the names
    /// READMEs use. In one pass, so `&amp;lt;` is `&lt;`. One not known, or no character's number, stays as written.
    private nonisolated static func decoded(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text.replacing(entity) { match -> String in
            let body = match.output.1
            guard body.first == "#" else { return entityNames[String(body)] ?? String(match.output.0) }
            let digits = body.dropFirst()
            let number =
                digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            guard let number, number != 0, let scalar = Unicode.Scalar(number) else { return String(match.output.0) }
            return String(Character(scalar))
        }
    }

    nonisolated(unsafe) private static let entity = /&(#[0-9]{1,7}|#[xX][0-9A-Fa-f]{1,6}|[A-Za-z][A-Za-z0-9]{1,7});/
    private static let entityNames: [String: String] = [
        "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "amp": "&", "nbsp": " ", "copy": "©", "reg": "®",
        "trade": "™", "mdash": "—", "ndash": "–", "hellip": "…", "middot": "·", "bull": "•", "laquo": "«",
        "raquo": "»", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "larr": "←", "rarr": "→", "uarr": "↑",
        "darr": "↓", "times": "×", "deg": "°", "check": "✓", "star": "☆",
    ]
}
