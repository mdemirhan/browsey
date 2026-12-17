import Foundation

/// The size an SVG drawing gives itself, as its Preview's Actual Size shows it: its root's `width` and `height` in
/// pixels (points, inches and the other absolute units turned into them), or else its `viewBox`'s. Nil where it gives
/// none that can be read, or gives it in percent, which is the room it is drawn in.
public enum SVGSize {
    public static func of(_ svg: String) -> CGSize? {
        guard let open = svg.range(of: "<svg", options: .caseInsensitive) else { return nil }
        guard let close = svg[open.upperBound...].firstIndex(of: ">") else { return nil }
        let tag = String(svg[open.upperBound..<close])
        let width = attribute("width", in: tag).flatMap(pixels)
        let height = attribute("height", in: tag).flatMap(pixels)
        let box = attribute("viewBox", in: tag).map {
            $0.split(whereSeparator: { $0 == " " || $0 == "," || $0.isNewline || $0 == "\t" }).compactMap {
                Double($0)
            }
        }
        let boxSize = box.flatMap {
            $0.count == 4 && $0[2] > 0 && $0[3] > 0 ? CGSize(width: $0[2], height: $0[3]) : nil
        }
        switch (width, height) {
        case (let width?, let height?) where width > 0 && height > 0:
            return CGSize(width: width, height: height)
        case (let width?, nil) where width > 0:
            return boxSize.map { CGSize(width: width, height: width * $0.height / $0.width) }
        case (nil, let height?) where height > 0:
            return boxSize.map { CGSize(width: height * $0.width / $0.height, height: height) }
        default:
            return boxSize
        }
    }

    /// The value of `name` in a tag's attributes, in either quotes.
    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "(?:^|\\s)" + name + "\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"
        guard let expression = try? NSRegularExpression(pattern: pattern),
            let match = expression.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag))
        else { return nil }
        for group in 1...2 {
            if let range = Range(match.range(at: group), in: tag) { return String(tag[range]) }
        }
        return nil
    }

    /// A length in CSS pixels; nil in percent, or in a unit that depends on the font (em, ex).
    private static func pixels(_ length: String) -> Double? {
        let trimmed = length.trimmingCharacters(in: .whitespaces).lowercased()
        let units: [(String, Double)] = [
            ("px", 1), ("pt", 4.0 / 3), ("pc", 16), ("in", 96), ("cm", 96 / 2.54), ("mm", 96 / 25.4),
        ]
        for (unit, scale) in units where trimmed.hasSuffix(unit) {
            return Double(trimmed.dropLast(unit.count)).map { $0 * scale }
        }
        return Double(trimmed)
    }
}
