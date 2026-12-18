import Foundation

/// The viewer's own look, one for the whole app: its appearance apart from the app's and a theme for each; and, as
/// chosen last in any pane (each pane has its own, `PaneViewSizes`), the text's size, whether its lines wrap and are
/// numbered, and for pictures, the tools shown and how RAW files show.
public struct ViewerSettings: Codable, Equatable, Sendable {
    public var appearance: String
    public var lightTheme: String
    public var darkTheme: String
    public var fontSize: Double
    public var wrapLines: Bool
    public var lineNumbers: Bool
    /// A file opens to Edit rather than Read: the one chosen last.
    public var opensForEditing: Bool
    /// Markdown opens to its Preview rather than its source: the one chosen last.
    public var opensPreview: Bool
    /// The picture tools shown, as last turned on or off.
    public var pictureTools: PictureToolsShown
    /// How a camera's RAW file shows: its embedded JPEG, the RAW rendered, or the one then the other, and what a RAW
    /// rendered is adjusted with.
    public var rawFiles: RawFilesOptions
    /// The buttons Show in Toolbar has ticked, for every viewer's bar: nil for a bar never changed, which follows
    /// today's default (`ViewerToolbar`).
    public var toolbarItems: [ViewerToolbarItem]?

    public static let fontSizes: ClosedRange<Double> = 9...32
    public static let defaults = ViewerSettings()

    public init(
        appearance: ViewerAppearance = .matchApp, lightTheme: String = ViewerTheme.defaultLightID,
        darkTheme: String = ViewerTheme.defaultDarkID, fontSize: Double = 13, wrapLines: Bool = true,
        lineNumbers: Bool = true, opensForEditing: Bool = false, opensPreview: Bool = true,
        pictureTools: PictureToolsShown = PictureToolsShown(), rawFiles: RawFilesOptions = RawFilesOptions(),
        toolbarItems: [ViewerToolbarItem]? = nil
    ) {
        self.appearance = appearance.rawValue
        self.lightTheme = lightTheme
        self.darkTheme = darkTheme
        self.fontSize = fontSize
        self.wrapLines = wrapLines
        self.lineNumbers = lineNumbers
        self.opensForEditing = opensForEditing
        self.opensPreview = opensPreview
        self.pictureTools = pictureTools
        self.rawFiles = rawFiles
        self.toolbarItems = toolbarItems
    }

    /// These, what a file opens to (Read or Edit, Source or Preview) left as at first: what changes how the file
    /// shown looks.
    public var look: ViewerSettings {
        var look = self
        look.opensForEditing = Self.defaults.opensForEditing
        look.opensPreview = Self.defaults.opensPreview
        return look
    }

    /// The text's size, whether its lines wrap and whether they are numbered, together.
    public var text: ViewerTextLook {
        get { ViewerTextLook(fontSize: fontSize, wrapLines: wrapLines, lineNumbers: lineNumbers) }
        set {
            fontSize = newValue.fontSize
            wrapLines = newValue.wrapLines
            lineNumbers = newValue.lineNumbers
        }
    }

    public var viewerAppearance: ViewerAppearance {
        get { ViewerAppearance(rawValue: appearance) ?? .matchApp }
        set { appearance = newValue.rawValue }
    }

    /// The theme the text area takes, with the app in `appAppearance`.
    public func theme(appAppearance: ThemeAppearance) -> ViewerTheme {
        let shown: ThemeAppearance =
            switch viewerAppearance {
            case .matchApp: appAppearance
            case .light: .light
            case .dark: .dark
            }
        return ViewerTheme.named(shown == .light ? lightTheme : darkTheme, appearance: shown)
    }

    /// A saved value read back: anything not understood takes its default.
    public static func sanitize(_ value: JSONNode?) -> ViewerSettings {
        let record = value?.object ?? [:]
        let d = defaults
        let appearance = record["appearance"]?.string.flatMap(ViewerAppearance.init(rawValue:)) ?? .matchApp
        let light = record["lightTheme"]?.string.flatMap { id in ViewerTheme.light.first { $0.id == id }?.id }
        let dark = record["darkTheme"]?.string.flatMap { id in ViewerTheme.dark.first { $0.id == id }?.id }
        let size = record["fontSize"]?.number.flatMap { fontSizes.contains($0) ? $0.rounded() : nil }
        return ViewerSettings(
            appearance: appearance, lightTheme: light ?? d.lightTheme, darkTheme: dark ?? d.darkTheme,
            fontSize: size ?? d.fontSize, wrapLines: record["wrapLines"]?.bool ?? d.wrapLines,
            lineNumbers: record["lineNumbers"]?.bool ?? d.lineNumbers,
            opensForEditing: record["opensForEditing"]?.bool ?? d.opensForEditing,
            opensPreview: record["opensPreview"]?.bool ?? d.opensPreview,
            pictureTools: PictureToolsShown.sanitize(record["pictureTools"]),
            rawFiles: RawFilesOptions.sanitize(record["rawFiles"], defaults: d.rawFiles),
            toolbarItems: ViewerToolbar.sanitize(record["toolbarItems"]))
    }
}

/// How the viewer shows text in a pane: its size (Bigger Text, Smaller Text, Default Text Size), whether its lines
/// wrap (Wrap Lines) and whether they are numbered (Line Numbers). Each pane has its own (`PaneViewSizes.viewerText`),
/// kept with the pane, its tab, at quit, and by a tab view that keeps it; the app's is the one chosen last in any pane
/// (`ViewerSettings`), which a pane with nothing to copy starts from.
public struct ViewerTextLook: Codable, Equatable, Sendable {
    public var fontSize: Double
    public var wrapLines: Bool
    public var lineNumbers: Bool

    public init(
        fontSize: Double = ViewerSettings.defaults.fontSize,
        wrapLines: Bool = ViewerSettings.defaults.wrapLines,
        lineNumbers: Bool = ViewerSettings.defaults.lineNumbers
    ) {
        self.fontSize = fontSize
        self.wrapLines = wrapLines
        self.lineNumbers = lineNumbers
    }

    /// Read part by part and checked, as `sanitize` reads it.
    public init(from decoder: any Decoder) throws {
        guard let look = Self.sanitize(try JSONNode(from: decoder)) else {
            throw DecodingError.typeMismatch(
                ViewerTextLook.self,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "not a record"))
        }
        self = look
    }

    /// A saved value read back, each part on its own: a part missing or not understood is `defaults`'; nil for no
    /// record at all.
    public static func sanitize(_ value: JSONNode?, defaults: ViewerTextLook = ViewerTextLook()) -> ViewerTextLook? {
        guard let record = value?.object else { return nil }
        let sizes = ViewerSettings.fontSizes
        return ViewerTextLook(
            fontSize: record["fontSize"]?.number.flatMap { sizes.contains($0) ? $0.rounded() : nil }
                ?? defaults.fontSize,
            wrapLines: record["wrapLines"]?.bool ?? defaults.wrapLines,
            lineNumbers: record["lineNumbers"]?.bool ?? defaults.lineNumbers)
    }

    /// `app` with each part that differs between `before` and this set to this one's, the rest as `app` has it: what a
    /// change in a pane writes to the app's, so a part changed in another pane meanwhile stays.
    public func changes(from before: ViewerTextLook, appliedTo app: ViewerTextLook) -> ViewerTextLook {
        var next = app
        if before.fontSize != fontSize { next.fontSize = fontSize }
        if before.wrapLines != wrapLines { next.wrapLines = wrapLines }
        if before.lineNumbers != lineNumbers { next.lineNumbers = lineNumbers }
        return next
    }

    /// As the list of tab views says it: "13 pt, lines wrapped, line numbers".
    public var summary: String {
        [
            "\(Int(fontSize)) pt", wrapLines ? "lines wrapped" : "lines not wrapped",
            lineNumbers ? "line numbers" : "no line numbers",
        ].joined(separator: ", ")
    }
}

/// A pane's Viewer view, kept with the pane in a saved tab and a workspace.
public struct ViewerPreference: Codable, Equatable, Sendable {
    /// How the Viewer view shows its file, saved as "mode".
    public enum Mode: String, Codable, Sendable {
        /// The file the pane's own selection leads with.
        case inPlace
        /// What the other pane selects (Follow).
        case following
    }

    public var mode: Mode
    /// The Viewer view shows what the other pane selects (Follow).
    public var follows: Bool { mode == .following }
    /// The file shown, which the pane selects again when the window comes back; nil for none, nothing selected.
    @NullEncoded public var path: DiskPath?
    /// Markdown shown as its preview rather than its source.
    public var preview: Bool
    /// The file was being edited, not only read.
    public var editing: Bool
    /// The view the pane goes back to as the Viewer view is left, which Esc and the ✕ go back to (under a folder's own
    /// Viewer, the pane's own view); nil for none, Icons then.
    public var before: ExplorerViewMode?

    /// A new pane's (a new tab's, a new window's) Viewer view, copied from the pane `from` keeps in the Viewer view:
    /// on the same file, Markdown as its Preview or its source as there, read rather than edited and following
    /// nothing, going back to the view that pane goes back to.
    public static func newPane(from viewer: ViewerPreference?) -> ViewerPreference {
        ViewerPreference(path: viewer?.path, preview: viewer?.preview ?? true, before: viewer?.before)
    }

    public init(
        follows: Bool = false, path: DiskPath?, preview: Bool = true, editing: Bool = false,
        before: ExplorerViewMode? = nil
    ) {
        self.mode = follows ? .following : .inPlace
        self.path = path
        self.preview = preview
        self.editing = editing
        self.before = before == .viewer ? nil : before
    }

    /// The same Viewer view on its own selection: a pane alone has no other pane to follow.
    public var unlinked: ViewerPreference {
        ViewerPreference(path: path, preview: preview, editing: editing, before: before)
    }

    /// A saved record read back, or nil for none or one not understood. One with no file was saying nothing is
    /// selected, and comes back saying so.
    public static func sanitize(_ value: JSONNode?) -> ViewerPreference? {
        guard let record = value?.object, let mode = record["mode"]?.string, ["inPlace", "following"].contains(mode)
        else { return nil }
        let path: DiskPath?
        switch record["path"] {
        case nil, .null?: path = nil
        // By the first byte: a top-level name may start with an accent alone, which text reads with the slash.
        case .string(let text)? where text.utf8.first == UInt8(ascii: "/"): path = DiskPath(text)
        default: return nil
        }
        return ViewerPreference(
            follows: mode == "following", path: path, preview: record["preview"]?.bool ?? true,
            editing: record["editing"]?.bool ?? false,
            before: record["before"]?.string.flatMap(ExplorerViewMode.init(rawValue:)))
    }
}
