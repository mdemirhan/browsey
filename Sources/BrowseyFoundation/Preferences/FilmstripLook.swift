// The Viewer's filmstrip: the size of its places, its captions and the side it runs along
import Foundation

/// The filmstrip's captions: none (at first), or each item's name below its place, on one line cut in the middle or on
/// up to two (the owner, 2026-12-07: "two lines look nice as well"). The name alone: Details' line would take room a
/// strip's small places don't have. None on top (the owner, 2026-12-07: on a strip's small places "i cannot read
/// anything").
public enum FilmstripCaption: String, Codable, CaseIterable, Sendable, Hashable {
    case none, oneLine, twoLines

    /// As a file has it: "under", the one line of the first build to have names, read as one line.
    public init?(saved: String) {
        self.init(rawValue: saved == "under" ? "oneLine" : saved)
    }

    /// How many lines the names take below the places.
    public var lineCount: Int {
        switch self {
        case .none: 0
        case .oneLine: 1
        case .twoLines: 2
        }
    }

    public var title: String {
        switch self {
        case .none: "None"
        case .oneLine: "One Line"
        case .twoLines: "Two Lines"
        }
    }

    public var command: AppCommand {
        switch self {
        case .none: .filmstripCaptionNone
        case .oneLine: .filmstripCaptionsOneLine
        case .twoLines: .filmstripCaptionsTwoLines
        }
    }
}

/// The side of the Viewer the filmstrip runs along: under the file shown, as Finder's Gallery has it (at first), or
/// down its right side, which leaves a wide pane's picture its height (the owner, 2026-12-08). Not the left, where the
/// folder tree is.
public enum FilmstripSide: String, Codable, CaseIterable, Sendable, Hashable {
    case bottom, right

    /// As the options menus list it, under the Filmstrip heading after its captions.
    public var title: String {
        switch self {
        case .bottom: "At Bottom"
        case .right: "On Right"
        }
    }

    public var command: AppCommand {
        switch self {
        case .bottom: .filmstripAtBottom
        case .right: .filmstripOnRight
        }
    }

    /// Its places run down the pane rather than across it.
    public var isVertical: Bool { self == .right }
}

/// How the Viewer's filmstrip shows its items: the side of a place, set by dragging the strip's inner edge, its
/// captions, and the side of the Viewer it runs along. Each pane's, the app's as set last, kept by a folder's view and
/// a tab view on the Viewer's Filmstrip line, as a preview view's size and captions are.
public struct FilmstripLook: Codable, Equatable, Sendable, Hashable {
    /// A place's side, in points (`AppPreferenceLimits.filmstripSizeRange`).
    public var size: Int
    public var caption: FilmstripCaption
    public var side: FilmstripSide

    public init(
        size: Int = AppPreferenceLimits.filmstripSizeDefault, caption: FilmstripCaption = .none,
        side: FilmstripSide = .bottom
    ) {
        self.size = AppPreferenceLimits.clampFilmstripSize(Double(size))
        self.caption = caption
        self.side = side
    }

    /// A place of 64 points with no captions, at the bottom: the strip as it was before it had a size, captions or a
    /// side.
    public static let first = FilmstripLook()

    /// What a Filmstrip Captions or side `command` makes of `look`; any other command leaves it as it is.
    public static func apply(_ command: AppCommand, to look: inout FilmstripLook) {
        if let caption = FilmstripCaption.allCases.first(where: { $0.command == command }) { look.caption = caption }
        if let side = FilmstripSide.allCases.first(where: { $0.command == command }) { look.side = side }
    }

    /// As a line names it: "64 pt, no names", "96 pt, names on one line", "96 pt, names on two lines, on the right".
    public var summary: String {
        let names = caption == .none ? "no names" : "names on \(caption == .oneLine ? "one line" : "two lines")"
        return "\(size) pt, \(names)\(side == .right ? ", on the right" : "")"
    }

    private enum CodingKeys: String, CodingKey { case size, caption, side }

    /// Read part by part: one the file doesn't have, or doesn't know, is as the strip first is; a size out of its range
    /// is held to it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let size = SavedSize.number(try? container.decode(JSONNode.self, forKey: .size))
        let caption = (try? container.decode(String.self, forKey: .caption)).flatMap(FilmstripCaption.init(saved:))
        let side = (try? container.decode(String.self, forKey: .side)).flatMap(FilmstripSide.init(rawValue:))
        self.init(
            size: size.map { AppPreferenceLimits.clampFilmstripSize($0) } ?? Self.first.size,
            caption: caption ?? Self.first.caption, side: side ?? Self.first.side)
    }

    /// As a file has it (`viewerFilmstrip`: `size`, `caption`, `side`), each part checked on its own: one the file
    /// doesn't say, or says wrongly, is `fallback`'s. Nil and what is no record give `fallback`.
    public static func sanitize(_ value: JSONNode?, _ fallback: FilmstripLook) -> FilmstripLook {
        guard let record = value?.object else { return fallback }
        let size = SavedSize.number(record["size"]).map { AppPreferenceLimits.clampFilmstripSize($0) }
        let caption = record["caption"]?.string.flatMap(FilmstripCaption.init(saved:))
        let side = record["side"]?.string.flatMap(FilmstripSide.init(rawValue:))
        return FilmstripLook(
            size: size ?? fallback.size, caption: caption ?? fallback.caption, side: side ?? fallback.side)
    }
}

extension AppPreferenceLimits {
    /// The filmstrip's place: from small enough to keep the picture its room to large enough to tell shots apart, and
    /// no larger than the Icons view's largest previews from Quick Look (256 pixels) stay sharp on a Retina screen. A
    /// larger strip needs larger previews, which are another question (`docs/decisions/views.md`, "The filmstrip").
    public static let filmstripSizeRange = 48...128
    /// The strip's place before it could be sized.
    public static let filmstripSizeDefault = 64

    /// A filmstrip size within its range, in whole points.
    public static func clampFilmstripSize(_ value: Double) -> Int {
        clampRounded(value, Double(filmstripSizeRange.lowerBound), Double(filmstripSizeRange.upperBound))
    }
}
