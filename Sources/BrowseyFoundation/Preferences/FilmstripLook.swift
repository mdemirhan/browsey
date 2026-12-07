// The Viewer's filmstrip: the size of its places and its captions
import Foundation

/// The filmstrip's captions: none (at first), each item's name below its place, or on top of a picture's foot on a dark
/// fade, as the preview views put theirs. One line, the name alone: a strip's places are small, and Details' second
/// line would take as much room again. What isn't a picture (a folder, a document, an icon) keeps its name below its
/// icon, inside its place, as in the preview views.
public enum FilmstripCaption: String, Codable, CaseIterable, Sendable, Hashable {
    case none, under, over

    public var title: String {
        switch self {
        case .none: "None"
        case .under: "Below"
        case .over: "On Top"
        }
    }

    public var command: AppCommand {
        switch self {
        case .none: .filmstripCaptionNone
        case .under: .filmstripCaptionsUnder
        case .over: .filmstripCaptionsOver
        }
    }
}

/// How the Viewer's filmstrip shows its items: the side of a place, set by dragging the strip's top edge, and its
/// captions. Each pane's, the app's as set last, kept by a folder's view and a tab view on the Viewer's Filmstrip line,
/// as a preview view's size and captions are.
public struct FilmstripLook: Codable, Equatable, Sendable, Hashable {
    /// A place's side, in points (`AppPreferenceLimits.filmstripSizeRange`).
    public var size: Int
    public var caption: FilmstripCaption

    public init(size: Int = AppPreferenceLimits.filmstripSizeDefault, caption: FilmstripCaption = .none) {
        self.size = AppPreferenceLimits.clampFilmstripSize(Double(size))
        self.caption = caption
    }

    /// A place of 64 points with no captions: the strip as it was before it had either.
    public static let first = FilmstripLook()

    /// What a Filmstrip Captions `command` makes of `look`; any other command leaves it as it is.
    public static func apply(_ command: AppCommand, to look: inout FilmstripLook) {
        if let caption = FilmstripCaption.allCases.first(where: { $0.command == command }) { look.caption = caption }
    }

    /// As a line names it: "64 pt, names below", "96 pt, no names".
    public var summary: String {
        let names =
            switch caption {
            case .none: "no names"
            case .under: "names below"
            case .over: "names on top"
            }
        return "\(size) pt, \(names)"
    }

    private enum CodingKeys: String, CodingKey { case size, caption }

    /// Read part by part: one the file doesn't have, or doesn't know, is as the strip first is; a size out of its range
    /// is held to it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let size = SavedSize.number(try? container.decode(JSONNode.self, forKey: .size))
        let caption = (try? container.decode(String.self, forKey: .caption)).flatMap(FilmstripCaption.init(rawValue:))
        self.init(
            size: size.map { AppPreferenceLimits.clampFilmstripSize($0) } ?? Self.first.size,
            caption: caption ?? Self.first.caption)
    }

    /// As a file has it (`viewerFilmstrip`: `size`, `caption`), each part checked on its own: one the file doesn't say,
    /// or says wrongly, is `fallback`'s. Nil and what is no record give `fallback`.
    public static func sanitize(_ value: JSONNode?, _ fallback: FilmstripLook) -> FilmstripLook {
        guard let record = value?.object else { return fallback }
        let size = SavedSize.number(record["size"]).map { AppPreferenceLimits.clampFilmstripSize($0) }
        let caption = record["caption"]?.string.flatMap(FilmstripCaption.init(rawValue:))
        return FilmstripLook(size: size ?? fallback.size, caption: caption ?? fallback.caption)
    }
}

extension AppPreferenceLimits {
    /// The filmstrip's place: from small enough to keep the picture its room to large enough to tell shots apart.
    public static let filmstripSizeRange = 48...160
    /// The strip's place before it could be sized.
    public static let filmstripSizeDefault = 64

    /// A filmstrip size within its range, in whole points.
    public static func clampFilmstripSize(_ value: Double) -> Int {
        clampRounded(value, Double(filmstripSizeRange.lowerBound), Double(filmstripSizeRange.upperBound))
    }
}
