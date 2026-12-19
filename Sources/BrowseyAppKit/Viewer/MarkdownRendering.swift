import AppKit
import BrowseyFoundation

/// Markdown as the viewer's Preview shows it: the system's parser, drawn in the viewer's theme. A picture on the disk
/// shows once it has been read (`MarkdownImages`), from Markdown or an HTML `<img>` (`MarkdownHTML`); one on the web
/// is never fetched and shows as its text, as does one not read. Links stay links, which the viewer follows
/// (`MarkdownLink`). A table is a table: each cell a paragraph in its own block of an `NSTextTable`, the header row
/// bold on the code background, each column aligned as the Markdown says, which the Preview's text view draws as it
/// lays out with TextKit 1.
enum MarkdownRendering {
    /// The line of the Markdown a piece of the Preview comes from, counted from 1: the source and the Preview keep
    /// their place between them by it.
    static let sourceLine = NSAttributedString.Key("Browsey.markdownSourceLine")

    @MainActor
    static func render(_ markdown: String, theme: ViewerTheme, fontSize: Double) -> NSAttributedString {
        render(markdown, theme: theme, fontSize: fontSize, file: nil, images: MarkdownImages()).text
    }

    /// The Preview of `markdown`, ready to show: `made`, then its pictures' cells put in (`dress`).
    @MainActor
    static func render(
        _ markdown: String, theme: ViewerTheme, fontSize: Double, file: URL?, images: MarkdownImages
    ) -> (text: NSAttributedString, named: [URL], untried: [URL]) {
        let made = made(markdown, theme: theme, fontSize: fontSize, file: file, images: images)
        return (dress(made.text), made.named, made.untried)
    }

    /// `font` with `trait` added (bold, italic), by its descriptor: the font manager, which is the main thread's
    /// alone, isn't asked, as the Preview is made off it. `font` itself when the family has no such face.
    nonisolated static func withTrait(_ trait: NSFontDescriptor.SymbolicTraits, of font: NSFont) -> NSFont {
        let descriptor = font.fontDescriptor
        return NSFont(
            descriptor: descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(trait)), size: font.pointSize)
            ?? font
    }

    /// The Preview of `markdown`, made on any thread: the parse and the text's attributes, which take about a second
    /// for a megabyte of Markdown, are the viewer's to make off the main actor. Its pictures are places
    /// (`MarkdownPicture`) whose cells AppKit makes only on the main actor, which `dress` puts in there.
    /// `file`: the Markdown file's own address, which a picture's relative path is read from; `images`: the pictures
    /// read so far. `named`: the pictures on the disk it names, each once, in order; `untried`: those of them `images`
    /// hasn't tried.
    nonisolated static func made(
        _ markdown: String, theme: ViewerTheme, fontSize: Double, file: URL?, images: MarkdownImages
    ) -> MarkdownPreview {
        var named: [URL] = []
        var untried: [URL] = []
        func found(_ url: URL, image: NSImage?) {
            if !named.contains(url) { named.append(url) }
            if image == nil, !images.tried(url), !untried.contains(url) { untried.append(url) }
        }
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false, interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible,
            appliesSourcePositionAttributes: true)
        guard let parsed = try? AttributedString(markdown: markdown, options: options, baseURL: file) else {
            return MarkdownPreview(
                text: NSAttributedString(string: markdown, attributes: [.foregroundColor: NSColor(theme.text)]),
                named: [], untried: [])
        }
        let result = NSMutableAttributedString()
        let text = NSColor(theme.text)
        let body = ThemeFonts.sans(fontSize + 1)
        let codeBackground = NSColor(theme.currentLine)
        var previousBlock: Int?
        var previousListItem: Int?
        var previousAttributes: [NSAttributedString.Key: Any] = [:]
        var previousWasCell = false
        var previousWasCode = false
        /// The picture the run before showed, and its block.
        var previousImage: (url: URL, block: Int?)?
        /// Where the text ends when all a list item has so far is its bullet and its task's box: a picture next starts
        /// the item.
        var bareItemEndsAt: Int?
        var tables: [Int: NSTextTable] = [:]
        /// The cell the run before was in, to give the cells a row leaves empty blocks of their own.
        var lastCell: TablePlace?
        /// Puts `paragraph` in the cell at `row` and `column` of `table`, bordered, the header row shaded, aligned as
        /// its column says.
        func tableCell(
            _ row: Int, _ column: Int, of table: NSTextTable, columns: [PresentationIntent.TableColumn],
            in paragraph: NSMutableParagraphStyle
        ) {
            let block = NSTextTableBlock(
                table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
            block.setWidth(0.5, type: .absoluteValueType, for: .border)
            block.setBorderColor(NSColor(theme.gutterText).withAlphaComponent(0.5))
            block.setWidth(5, type: .absoluteValueType, for: .padding)
            if row == 0 { block.backgroundColor = codeBackground }
            paragraph.textBlocks = [block]
            paragraph.paragraphSpacing = 0
            paragraph.alignment =
                switch columns.indices.contains(column) ? columns[column].alignment : .left {
                case .center: .center
                case .right: .right
                default: .natural
                }
        }
        /// An empty cell has no run of its own, and with no block TextKit puts the next cell in its place: each cell
        /// between the one before (`from`) and the next (`to`) is an empty paragraph in its own block. The rest of the
        /// row `from` ends, then the start of the row `to` begins.
        func emptyCells(from previous: TablePlace?, to next: TablePlace?) {
            func empty(_ place: TablePlace, row: Int, column: Int) {
                let paragraph = NSMutableParagraphStyle()
                tableCell(row, column, of: place.table, columns: place.columns, in: paragraph)
                result.append(
                    NSAttributedString(
                        string: "\n", attributes: [.font: body, .foregroundColor: text, .paragraphStyle: paragraph]))
            }
            if let previous, previous.id != next?.id || previous.row != next?.row {
                for column in (previous.column + 1)..<max(previous.column + 1, previous.table.numberOfColumns) {
                    empty(previous, row: previous.row, column: column)
                }
            }
            guard let next else { return }
            // A row with no text at all has no run: each of its cells is empty, from the row after the one before (or
            // the header row) up to the row `next` is in.
            let firstRow = previous.map { $0.id == next.id ? $0.row + 1 : 0 } ?? 0
            for row in firstRow..<max(firstRow, next.row) {
                for column in 0..<next.table.numberOfColumns { empty(next, row: row, column: column) }
            }
            let first = previous.map { $0.id == next.id && $0.row == next.row ? $0.column + 1 : 0 } ?? 0
            for column in first..<max(first, next.column) { empty(next, row: next.row, column: column) }
        }
        let headingSizes: [Double] = [1.9, 1.5, 1.25, 1.1, 1.0, 0.95]
        func heading(_ level: Int) -> NSFont {
            ThemeFonts.sans(fontSize * headingSizes[min(max(level, 1), 6) - 1] + 1, .bold)
        }
        /// `attributes` in the HTML tags `tags`, the outermost first.
        func styled(
            _ attributes: [NSAttributedString.Key: Any], by tags: [MarkdownHTML.Tag]
        ) -> [NSAttributedString.Key: Any] {
            var styled = attributes
            for tag in tags {
                let font = styled[.font] as? NSFont ?? body
                switch tag.name {
                case "b", "strong", "summary": styled[.font] = withTrait(.bold, of: font)
                case "i", "em": styled[.font] = withTrait(.italic, of: font)
                case "code", "kbd", "samp", "tt", "pre":
                    // `<pre><code>` is one code font, not one smaller again. In `<b>` or `<i>` it is bold or italic too.
                    if !font.isFixedPitch {
                        var mono = ThemeFonts.mono(Double(font.pointSize) - 1)
                        for trait in [NSFontDescriptor.SymbolicTraits.bold, .italic]
                        where font.fontDescriptor.symbolicTraits.contains(trait) {
                            mono = withTrait(trait, of: mono)
                        }
                        styled[.font] = mono
                    }
                    styled[.foregroundColor] = NSColor(theme.color(for: .code))
                    styled[.backgroundColor] = codeBackground
                case "s", "del", "strike": styled[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                case "u", "ins": styled[.underlineStyle] = NSUnderlineStyle.single.rawValue
                case "mark": styled[.backgroundColor] = NSColor.systemYellow.withAlphaComponent(0.35)
                case "sup", "sub":
                    styled[.font] = NSFont(descriptor: font.fontDescriptor, size: font.pointSize * 0.75) ?? font
                    styled[.baselineOffset] = font.pointSize * (tag.name == "sup" ? 0.35 : -0.2)
                case "a":
                    guard let link = tag.link else { break }
                    styled[.link] = link
                    styled[.foregroundColor] = NSColor(theme.color(for: .link))
                case let name where name.count == 2 && name.hasPrefix("h"):
                    styled[.font] = heading(Int(name.dropFirst()) ?? 1)
                    styled[.foregroundColor] = NSColor(theme.color(for: .heading))
                default: break
                }
            }
            return styled
        }
        /// What a line break between paragraphs doesn't carry: TextKit paints a line break's background, underline and
        /// strikethrough to the end of its line, and it is no link and no line of the Markdown.
        let notOnLineBreaks: [NSAttributedString.Key] = [
            .backgroundColor, .link, .strikethroughStyle, .underlineStyle, .baselineOffset, Self.sourceLine,
        ]
        /// The HTML tags open in the block `tagsBlock`, from its HTML so far: they style the Markdown after them in it.
        var openTags: [MarkdownHTML.Tag] = []
        var tagsBlock: Int?
        /// A block element's tag that showed nothing in a paragraph (`<li>` in a table's cell): the next piece of the
        /// same block starts a line.
        var lineDue = false
        var runNumber = 0

        for run in parsed.runs {
            runNumber += 1
            // Only the run right after a picture's may be more of its text: anything between (a `<br>`) ends it.
            let imageBefore = previousImage
            previousImage = nil
            var piece = String(parsed[run.range].characters)
            let intent = run.presentationIntent
            let components = intent?.components ?? []
            let inlineHTML = run.inlinePresentationIntent?.contains(.inlineHTML) ?? false
            let blockHTML = run.inlinePresentationIntent?.contains(.blockHTML) ?? false
            // A block of HTML comes with no block of its own, or its list's or quote's: it is given one, so it is a
            // paragraph of its own.
            let block = blockHTML ? -runNumber : components.first?.identity
            if block != tagsBlock {
                openTags = []
                tagsBlock = block
            }
            // HTML is read as a browser shows it (`MarkdownHTML`); a piece that shows nothing, a comment or a tag
            // alone, takes no place.
            let html = inlineHTML || blockHTML ? MarkdownHTML.parts(of: piece, file: file, open: &openTags) : nil
            if html?.isEmpty == true {
                lineDue = lineDue || (inlineHTML && MarkdownHTML.startsParagraph(piece))
                continue
            }
            // The Markdown's own line break after a `<br>` is a space, which would start the next line.
            if run.inlinePresentationIntent?.contains(.softBreak) == true, result.length > 0,
                result.mutableString.character(at: result.length - 1) == 0x2028
            {
                continue
            }
            var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: text, .font: body]
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacing = CGFloat(fontSize) * 0.6
            paragraph.lineHeightMultiple = 1.15
            var prefix = ""
            var listDepth = 0
            var cell: (table: Int, columns: [PresentationIntent.TableColumn], row: Int, column: Int)?
            var isCode = false
            var isBullet = false

            // A run in a nested list is in each item around it, the innermost first: that one alone is its item, and
            // its bullet or number is the list right around it's.
            var innermostItem = true
            for (index, component) in components.enumerated() {
                switch component.kind {
                case .header(let level):
                    attributes[.font] = heading(level)
                    attributes[.foregroundColor] = NSColor(theme.color(for: .heading))
                    paragraph.paragraphSpacingBefore = CGFloat(fontSize) * 0.8
                case .codeBlock:
                    isCode = true
                    attributes[.font] = ThemeFonts.mono(fontSize)
                    attributes[.backgroundColor] = codeBackground
                    attributes[.foregroundColor] = NSColor(theme.color(for: .code))
                case .blockQuote:
                    attributes[.foregroundColor] = NSColor(theme.color(for: .comment))
                    paragraph.headIndent += 16
                    paragraph.firstLineHeadIndent += 16
                case .listItem(let ordinal):
                    guard innermostItem else { break }
                    innermostItem = false
                    if previousListItem != component.identity {
                        previousListItem = component.identity
                        let list = components.indices.contains(index + 1) ? components[index + 1].kind : nil
                        let ordered = if case .orderedList = list { true } else { false }
                        prefix = ordered ? "\(ordinal).\t" : "•\t"
                        isBullet = !ordered
                    }
                case .orderedList, .unorderedList:
                    listDepth += 1
                case .thematicBreak:
                    attributes[.foregroundColor] = NSColor(theme.gutterText)
                case .tableCell(let column):
                    cell = (0, [], 0, column)
                case .tableHeaderRow:
                    cell?.row = 0
                case .tableRow(let row):
                    cell?.row = row
                case .table(let columns):
                    cell?.table = component.identity
                    cell?.columns = columns
                default:
                    break
                }
            }
            // A task's `[ ]` or `[x]` is a box, in the bullet's place or after the number; it can't be ticked here.
            // In code it is what the code says.
            // Only in plain text right at the start of the item's paragraph: `**[x] done**`, a quote's or a heading's
            // `[ ]` is no task.
            let inCode = isCode || run.inlinePresentationIntent?.contains(.code) == true
            let startsItsItem =
                components.count >= 2 && { if case .paragraph = components[0].kind { true } else { false } }()
                && { if case .listItem = components[1].kind { true } else { false } }()
            let plain =
                (run.inlinePresentationIntent ?? []).isEmpty && run.link == nil && run.imageURL == nil
                && openTags.isEmpty
            if !prefix.isEmpty, html == nil, !inCode, startsItsItem, plain,
                let task = piece.prefixMatch(of: #/\[([ xX])\] /#)
            {
                let box = task.output.1 == " " ? "☐" : "☑"
                prefix = isBullet ? "\(box)\t" : prefix + "\(box) "
                piece = String(piece[task.range.upperBound...])
            }
            // Inside a quote's indent. Only the line with the bullet starts left of the text: an item's next paragraph,
            // or its code, lines up with its text.
            if listDepth > 0 {
                let indent = paragraph.headIndent + CGFloat(listDepth) * 22
                paragraph.headIndent = indent
                paragraph.firstLineHeadIndent = prefix.isEmpty ? indent : indent - 18
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            }
            var place: TablePlace?
            if let cell {
                let table =
                    tables[cell.table]
                    ?? {
                        let table = NSTextTable()
                        table.numberOfColumns = max(cell.columns.count, 1)
                        table.collapsesBorders = true
                        tables[cell.table] = table
                        return table
                    }()
                place = TablePlace(
                    id: cell.table, table: table, columns: cell.columns, row: cell.row, column: cell.column)
                if cell.row == 0 { attributes[.font] = ThemeFonts.sans(fontSize + 1, .bold) }
                tableCell(cell.row, cell.column, of: table, columns: cell.columns, in: paragraph)
            }
            attributes[.paragraphStyle] = paragraph
            if let line = run.markdownSourcePosition?.startLine { attributes[Self.sourceLine] = line }
            // The bullet, or the number, and the task's box are the block's, not its first word's: no link, code or
            // emphasis.
            var bulletAttributes = attributes
            bulletAttributes[.backgroundColor] = nil
            func appendPrefix() {
                guard !prefix.isEmpty else { return }
                result.append(NSAttributedString(string: prefix, attributes: bulletAttributes))
                prefix = ""
            }

            if let inline = run.inlinePresentationIntent {
                let size = (attributes[.font] as? NSFont)?.pointSize ?? body.pointSize
                if inline.contains(.code) {
                    attributes[.font] = ThemeFonts.mono(Double(size) - 1)
                    attributes[.foregroundColor] = NSColor(theme.color(for: .code))
                    attributes[.backgroundColor] = codeBackground
                }
                if inline.contains(.stronglyEmphasized) {
                    attributes[.font] = withTrait(.bold, of: attributes[.font] as? NSFont ?? body)
                }
                if inline.contains(.emphasized) {
                    attributes[.font] = withTrait(.italic, of: attributes[.font] as? NSFont ?? body)
                }
                if inline.contains(.strikethrough) {
                    attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                }
            }
            if let link = run.link {
                attributes[.link] = link
                attributes[.foregroundColor] = NSColor(theme.color(for: .link))
            }
            if html == nil, !openTags.isEmpty { attributes = styled(attributes, by: openTags) }

            // A code block's own line break ends it (below).
            if let previousBlock, block != previousBlock, !previousWasCode {
                // The line break ends the paragraph before it: next to a table it is that paragraph's, so a cell's
                // block ends with its cell, and the paragraph before a table doesn't end in the table's first cell.
                // It carries none of `notOnLineBreaks`, so the next block is found at its own first line too.
                let nearTable = previousWasCell || cell != nil
                var lineBreak = nearTable ? previousAttributes : attributes
                for key in notOnLineBreaks { lineBreak[key] = nil }
                result.append(NSAttributedString(string: "\n", attributes: lineBreak))
            }
            if block != previousBlock {
                emptyCells(from: lastCell, to: place)
                lastCell = place
            }
            if lineDue, block == previousBlock {
                var lineBreak = attributes
                for key in notOnLineBreaks { lineBreak[key] = nil }
                result.append(NSAttributedString(string: "\u{2028}", attributes: lineBreak))
            }
            lineDue = false
            previousBlock = block
            previousWasCell = cell != nil
            previousWasCode = isCode
            previousAttributes = attributes
            if let html {
                if blockHTML && MarkdownHTML.isCentered(piece) { paragraph.alignment = .center }
                if html.contains(where: { if case .picture = $0 { true } else { false } }) {
                    paragraph.lineHeightMultiple = 1
                }
                // After the bullet, or after a task's box alone.
                let startsItem = !prefix.isEmpty || bareItemEndsAt == result.length
                bareItemEndsAt = nil
                appendPrefix()
                for (index, part) in html.enumerated() {
                    switch part {
                    case .text(let words, let tags):
                        let shown = NSMutableAttributedString(string: words, attributes: styled(attributes, by: tags))
                        // HTML's line breaks (`<br>`, a `<pre>`'s lines) carry none of `notOnLineBreaks` either. Found
                        // in one pass: a `<pre>` may have thousands.
                        let characters = shown.mutableString
                        var rest = NSRange(location: 0, length: characters.length)
                        while case let found = characters.range(of: "\u{2028}", options: .literal, range: rest),
                            found.location != NSNotFound
                        {
                            for key in notOnLineBreaks { shown.removeAttribute(key, range: found) }
                            rest = NSRange(location: NSMaxRange(found), length: characters.length - NSMaxRange(found))
                        }
                        result.append(shown)
                    case .paragraphBreak:
                        var lineBreak = attributes
                        for key in notOnLineBreaks { lineBreak[key] = nil }
                        result.append(NSAttributedString(string: blockHTML ? "\n" : "\u{2028}", attributes: lineBreak))
                    case .picture(let picture, let tags):
                        let around = styled(attributes, by: tags)
                        let image = picture.url.flatMap { $0.isFileURL ? images[$0] : nil }
                        if let url = picture.url, url.isFileURL { found(url, image: image) }
                        guard let image else {
                            result.append(NSAttributedString(string: picture.alt, attributes: around))
                            break
                        }
                        // Starting a list item, it hangs from the bullet's line, as a Markdown picture does.
                        let ascent =
                            startsItem && index == 0 ? ((bulletAttributes[.font] as? NSFont) ?? body).ascender : nil
                        var pictured = around
                        pictured[.attachment] = MarkdownPicture(
                            image, size: picture.size(of: image.size), hangsFrom: ascent)
                        result.append(NSAttributedString(string: "\u{FFFC}", attributes: pictured))
                    }
                }
                continue
            }
            // A picture read takes the place of its text. Its text may be several runs (`![a *b*](c.png)`): the
            // picture goes in once, for the first.
            let picture = run.imageURL.flatMap(MarkdownImages.fileAddress)
            let image = picture.flatMap { images[$0] }
            if let picture { found(picture, image: image) }
            defer { previousImage = image == nil ? nil : picture.map { ($0, block) } }
            if let image {
                guard imageBefore?.url != picture || imageBefore?.block != block else { continue }
                // Starting a list item, after its task's box too, it hangs from the bullet's line, so the bullet is at
                // its top.
                let startsItem = !prefix.isEmpty || bareItemEndsAt == result.length
                let ascent = startsItem ? ((bulletAttributes[.font] as? NSFont) ?? body).ascender : nil
                let attachment = MarkdownPicture(image, hangsFrom: ascent)
                // The line is the picture's height: the text's line spacing under a tall picture is a gap.
                let tight = (paragraph.mutableCopy() as? NSMutableParagraphStyle) ?? paragraph
                tight.lineHeightMultiple = 1
                attributes[.paragraphStyle] = tight
                bulletAttributes[.paragraphStyle] = tight
                appendPrefix()
                attributes[.attachment] = attachment
                result.append(NSAttributedString(string: "\u{FFFC}", attributes: attributes))
                continue
            }
            var shown =
                components.contains { if case .thematicBreak = $0.kind { true } else { false } }
                ? String(repeating: "─", count: 24) : piece
            if isCode {
                // A code block's text ends in its own line break, painted to the end of the line with the code's
                // background as its other lines' are: no line break between blocks follows it, which would be an empty
                // line. Its lines are one block, with the paragraph's space after the last only.
                if !shown.hasSuffix("\n") { shown += "\n" }
                if let lastBreak = shown.dropLast().lastIndex(of: "\n") {
                    let tight = (paragraph.mutableCopy() as? NSMutableParagraphStyle) ?? paragraph
                    tight.paragraphSpacing = 0
                    var lines = attributes
                    lines[.paragraphStyle] = tight
                    bulletAttributes[.paragraphStyle] = tight
                    appendPrefix()
                    result.append(NSAttributedString(string: String(shown[...lastBreak]), attributes: lines))
                    shown = String(shown[shown.index(after: lastBreak)...])
                }
            }
            // A Markdown line break (two spaces or `\` at a line's end) breaks the line, in the same paragraph, as
            // `<br>` does; the space after a `<br>` doesn't start the next line.
            if run.inlinePresentationIntent?.contains(.lineBreak) == true, shown == "\n" {
                var lineBreak = attributes
                for key in notOnLineBreaks { lineBreak[key] = nil }
                appendPrefix()
                result.append(NSAttributedString(string: "\u{2028}", attributes: lineBreak))
                continue
            }
            if !isCode, !inCode, prefix.isEmpty, shown.hasPrefix(" "), result.length > 0,
                result.mutableString.character(at: result.length - 1) == 0x2028
            {
                shown.removeFirst()
            }
            let bare = shown.isEmpty && !prefix.isEmpty
            appendPrefix()
            result.append(NSAttributedString(string: shown, attributes: attributes))
            bareItemEndsAt = bare ? result.length : nil
        }
        if let lastCell, lastCell.column + 1 < lastCell.table.numberOfColumns {
            var lineBreak = previousAttributes
            for key in notOnLineBreaks { lineBreak[key] = nil }
            result.append(NSAttributedString(string: "\n", attributes: lineBreak))
            emptyCells(from: lastCell, to: nil)
        }
        return MarkdownPreview(text: result, named: named, untried: untried)
    }

    /// `text` with each picture's cell put in, made at the size its place says: on the main actor, where AppKit makes
    /// cells. A picture is copied to be given a size of its own, so the one read stays as it was.
    @MainActor
    @discardableResult
    static func dress(_ text: NSAttributedString) -> NSAttributedString {
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            // Asked for its cell, an attachment makes one of its own: whether it is dressed is kept apart.
            guard let place = value as? MarkdownPicture, !place.isDressed else { return }
            place.isDressed = true
            var picture = place.picture
            if let size = place.size {
                let sized = (picture.copy() as? NSImage) ?? picture
                sized.size = size
                picture = sized
            }
            place.attachmentCell = MarkdownImageCell(picture: picture, hangsFrom: place.hangsFrom)
        }
        return text
    }

    /// Where the Preview `text` shows the Markdown's line `line` (from 1): the first piece from the last line on it or
    /// before it that a piece comes from, the block the line is in. A block of HTML comes from its first line however
    /// many pieces its tags make of it (its lines, its paragraphs), so it is found at its start.
    static func location(ofSourceLine line: Int, in text: NSAttributedString) -> Int {
        var found = 0
        var foundLine = Int.min
        text.enumerateAttribute(sourceLine, in: NSRange(location: 0, length: text.length)) { value, range, stop in
            guard let start = value as? Int else { return }
            if start > line {
                stop.pointee = true
            } else if start > foundLine {
                found = range.location
                foundLine = start
            }
        }
        return found
    }

    /// Where the Preview `text` shows the first piece from the Markdown's line `line` (from 1) on: a heading's, or what
    /// follows an HTML anchor (`<a name="setup"></a>`) that shows nothing itself. Nil when nothing comes from it on.
    static func location(fromSourceLine line: Int, in text: NSAttributedString) -> Int? {
        var found: Int?
        text.enumerateAttribute(sourceLine, in: NSRange(location: 0, length: text.length)) { value, range, stop in
            guard let start = value as? Int, start >= line else { return }
            found = range.location
            stop.pointee = true
        }
        return found
    }

    /// The Markdown's line (from 1) the Preview `text` shows at `location`, or the next piece's; nil with none.
    static func sourceLine(at location: Int, in text: NSAttributedString) -> Int? {
        guard location < text.length else { return nil }
        var found: Int?
        let rest = NSRange(location: location, length: text.length - location)
        text.enumerateAttribute(sourceLine, in: rest) { value, _, stop in
            guard let line = value as? Int else { return }
            found = line
            stop.pointee = true
        }
        return found
    }
}

/// The Preview made off the main actor (`MarkdownRendering.made`), handed to it whole: the text isn't changed after it
/// is made, but by `dress` on the main actor once it is there.
struct MarkdownPreview: @unchecked Sendable {
    let text: NSAttributedString
    let named: [URL]
    let untried: [URL]
}

/// Where a picture goes in the Preview's text, made with the text off the main actor: the picture read, the size an
/// HTML `<img>` gives it (nil for its own) and the height it hangs from; its cell is put in on the main actor (`dress`).
final class MarkdownPicture: NSTextAttachment {
    let picture: NSImage
    let size: NSSize?
    let hangsFrom: CGFloat?
    /// Its cell is put in (`dress`), on the main actor only.
    nonisolated(unsafe) var isDressed = false

    init(_ picture: NSImage, size: NSSize? = nil, hangsFrom: CGFloat? = nil) {
        self.picture = picture
        self.size = size
        self.hangsFrom = hangsFrom
        super.init(data: nil, ofType: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// A cell of a Markdown table: which table, and where in it.
private struct TablePlace {
    let id: Int
    let table: NSTextTable
    let columns: [PresentationIntent.TableColumn]
    let row: Int
    let column: Int
}
