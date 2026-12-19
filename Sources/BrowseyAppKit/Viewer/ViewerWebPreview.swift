import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import UniformTypeIdentifiers
import WebKit

/// HTML's Preview, and SVG's: the page as a browser draws it, made from the text as it is typed, in a web view that
/// reads nothing from the network and runs none of the page's scripts.
///
/// - The page comes from the app (`PreviewPages`), not the disk: the text in the viewer, edits not saved included, and
///   what it names beside it (its style sheets, pictures and fonts, by a path relative to the file), read from the disk
///   off the main thread.
/// - A rule list blocks every load that isn't the app's (`http`, `https`, `ws`, `ftp`, a `file` address), and each page
///   says so to the web view again in its content security policy, with DNS prefetching off: a picture on the web would
///   tell whoever serves it that the file was read, as in Markdown's Preview.
/// - The page's scripts don't run; the app's own find (`QuickLookPageScript`) does, in the page's world, where no
///   script of the page's can meet it as none runs. The app's scrolling and zoom run in a world of their own.
/// - A link clicked is the viewer's, as in Markdown's Preview: a file opens in the app, a web page in the browser.
///   Nothing else leaves the page: a form, a page that sends itself elsewhere, a frame's own navigation.
/// - Nothing is kept between pages: no cookies, no storage, no cache on disk.
///
/// An SVG drawing is shown as a picture, in a page of the app's own around it: fitted to the room, on the background
/// behind pictures, and zoomed as a picture is. As an `<img>`, it loads nothing beside itself, as a browser draws one.
@MainActor
final class ViewerWebPreview: NSView, WKNavigationDelegate, WKUIDelegate {
    /// The view's keys and the file's menu, as the text's (`ViewerTextView`).
    var onEdit: () -> Void = {}
    var onLink: (MarkdownLink) -> Void = { _ in }
    /// The page is on screen, or the drawing's zoom changed: the bar and the menus follow.
    var onChange: () -> Void = {}

    private(set) var webView: PreviewWebView?
    private let pages = PreviewPages()
    /// Finds in the page shown; nothing in a drawing.
    private(set) lazy var pageFind = WebPageFind { [weak self] in
        self?.pages.document?.isDrawing == false ? self?.webView : nil
    }
    /// What the page shown was made from: the file, its text's changes and what it was shown as.
    private(set) var shows: Made?
    /// Where the page was scrolled to, to come back to once the same file's page is made again (an edit).
    private var placeToRestore: CGPoint?
    /// Waits for the rule list before the first page loads: no page is loaded without it.
    private var loading: Task<Void, Never>?
    /// The page last made again after its process stopped, and when.
    private(set) var reloadedAfterStop: (made: Made, at: ContinuousClock.Instant)?
    /// How long after the page was made again its process stopping again leaves it blank.
    static let reloadAgainAfter: Duration = .seconds(60)

    struct Made: Equatable {
        let file: Int
        let changes: Int
        let path: DiskPath
        let isDrawing: Bool
    }

    // MARK: A drawing's zoom

    /// The drawing's size as shown, as a share of its size fitted to the room: 1 fits it, as it opens.
    private(set) var drawingScale: CGFloat = 1
    /// The size the drawing gives itself (`SVGSize`), which Actual Size shows; nil where it gives none.
    private(set) var drawingSize: CGSize?
    static let drawingScales: ClosedRange<CGFloat> = 0.1...64
    static let drawingStep: CGFloat = 1.25

    /// The share of its fitted size the drawing shows at its own size; nil where it gives none.
    var drawingActualScale: CGFloat? {
        guard let size = drawingSize, size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else {
            return nil
        }
        let fit = min(bounds.width / size.width, bounds.height / size.height)
        return 1 / fit
    }

    var isDrawing: Bool { pages.document?.isDrawing == true }

    /// Shows the drawing at `scale` of its fitted size, within `drawingScales`, or at its own size where that is
    /// smaller (an icon in a large pane).
    func zoomDrawing(to scale: CGFloat) {
        let lowest = min(Self.drawingScales.lowerBound, drawingActualScale ?? Self.drawingScales.lowerBound)
        drawingScale = min(max(scale, lowest), Self.drawingScales.upperBound)
        applyDrawingScale()
        onChange()
    }

    /// The drawing at `drawingScale`, the point in the middle of the room staying there.
    private func applyDrawingScale() {
        guard isDrawing, let webView else { return }
        let zoomed = abs(drawingScale - 1) >= 0.001
        // In a function of its own: a name declared at the top would be declared again the next time, and fail.
        let script = """
            (() => {
              const b = document.body, s = document.scrollingElement;
              if (!b || !s) return;
              const x = (s.scrollLeft + s.clientWidth / 2) / Math.max(s.scrollWidth, 1);
              const y = (s.scrollTop + s.clientHeight / 2) / Math.max(s.scrollHeight, 1);
              b.style.setProperty('--scale', '\(drawingScale)');
              b.classList.toggle('zoomed', \(zoomed));
              s.scrollLeft = x * s.scrollWidth - s.clientWidth / 2;
              s.scrollTop = y * s.scrollHeight - s.clientHeight / 2;
            })();
            """
        webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { _ in }
    }

    // MARK: Showing

    /// Shows `text`, the file at `path`, as a page, or as a drawing where `isDrawing`; `made` names what it is made
    /// from, and one made from the same again is shown already. The same file again keeps its place, and a drawing its
    /// zoom.
    func show(_ text: String, path: DiskPath, isDrawing: Bool, made: Made, background: NSColor, textSize: Double) {
        guard made != shows else { return }
        let sameFile = shows.map { $0.file == made.file && $0.isDrawing == made.isDrawing } ?? false
        shows = made
        if !sameFile {
            drawingScale = 1
            placeToRestore = nil
        }
        drawingSize = isDrawing ? SVGSize.of(text) : nil
        pages.document = PreviewPages.Document(
            path: path, text: text, isDrawing: isDrawing, background: Self.css(background, in: self))
        let web = webView ?? makeWebView()
        web.pageZoom = isDrawing ? 1 : Self.pageZoom(forTextSize: textSize)
        loading?.cancel()
        loading = Task { [weak self] in
            // Where the page was, before it is made again from the edits.
            var place: CGPoint?
            if sameFile, !isDrawing,
                let answer = try? await web.callAsyncJavaScript(
                    "return [window.scrollX, window.scrollY]", arguments: [:], in: nil, contentWorld: .defaultClient)
                    as? [NSNumber], answer.count == 2
            {
                place = CGPoint(x: answer[0].doubleValue, y: answer[1].doubleValue)
            }
            guard let rules = await PreviewPages.rulesCompiled, let self, !Task.isCancelled, self.shows == made else {
                return
            }
            let controller = web.configuration.userContentController
            controller.removeAllContentRuleLists()
            controller.add(rules)
            self.placeToRestore = place
            web.load(URLRequest(url: PreviewPages.address(of: path, page: isDrawing)))
        }
    }

    /// The text's size, as a page's zoom: the viewer's size at first is the page's own.
    static func pageZoom(forTextSize size: Double) -> CGFloat { CGFloat(size / ViewerSettings().fontSize) }

    /// The text's size changed: the page follows it, as Markdown's Preview does. A drawing keeps its zoom.
    func setTextSize(_ size: Double) {
        guard let webView, !isDrawing else { return }
        webView.pageZoom = Self.pageZoom(forTextSize: size)
    }

    /// The background behind pictures changed: a drawing is shown on it.
    func setBackground(_ color: NSColor) {
        guard isDrawing, let webView, var document = pages.document else { return }
        document.background = Self.css(color, in: self)
        pages.document = document
        webView.evaluateJavaScript(
            "document.documentElement.style.background = '\(document.background)'", in: nil, in: .defaultClient
        ) { _ in }
    }

    /// Nothing shown: the page is let go, so it neither takes memory nor goes on drawing.
    func clear() {
        loading?.cancel()
        loading = nil
        shows = nil
        pages.document = nil
        pageFind.stopFinding()
        webView?.loadHTMLString("", baseURL: nil)
    }

    /// The page or the drawing a page or part of one further, or back.
    func page(_ pages: CGFloat) {
        let script = """
            (() => {
              const s = document.scrollingElement;
              if (s) s.scrollBy(0, s.clientHeight * \(pages) * 0.9);
            })();
            """
        webView?.evaluateJavaScript(script, in: nil, in: .defaultClient) { _ in }
    }

    private func makeWebView() -> PreviewWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(pages, forURLScheme: PreviewPages.scheme)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.isFraudulentWebsiteWarningEnabled = false
        configuration.preferences.isElementFullscreenEnabled = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.allowsAirPlayForMediaPlayback = false
        let web = PreviewWebView(frame: bounds, configuration: configuration)
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self
        web.uiDelegate = self
        // A link's preview, by a force click, would load the page it names.
        web.allowsLinkPreview = false
        web.allowsBackForwardNavigationGestures = false
        web.allowsMagnification = false
        web.setAccessibilityIdentifier("textViewer.webPreview")
        // The app's script in every frame of every page from the first: find, and what is selected, asked of all.
        QuickLookPageScript.install(in: web)
        web.onEdit = { [weak self] in self?.onEdit() }
        web.onMenu = { menu in Self.trimPageItems(of: menu) }
        addSubview(web)
        webView = web
        return web
    }

    /// The web view's own items a page shown here has no use for go (Reload, Back, opening and downloading what a link
    /// or a picture names). A right-click never brings this menu up: the window shows the file's in its place
    /// (`fileMenuInPlaceOfTheirs`); another way of opening it (VoiceOver's Show Menu) does.
    private static func trimPageItems(of menu: NSMenu) {
        let unwanted: Set<String> = [
            "WKMenuItemIdentifierReload", "WKMenuItemIdentifierGoBack", "WKMenuItemIdentifierGoForward",
            "WKMenuItemIdentifierOpenLinkInNewWindow", "WKMenuItemIdentifierDownloadLinkedFile",
            "WKMenuItemIdentifierOpenImageInNewWindow", "WKMenuItemIdentifierDownloadImage",
            "WKMenuItemIdentifierOpenFrameInNewWindow", "WKMenuItemIdentifierDownloadMedia",
            "WKMenuItemIdentifierOpenMediaInNewWindow", "WKMenuItemIdentifierShowHideMediaControls",
            "WKMenuItemIdentifierToggleFullScreen", "WKMenuItemIdentifierToggleEnhancedFullScreen",
            "WKMenuItemIdentifierCopyImage", "WKMenuItemIdentifierCopyLink", "WKMenuItemIdentifierCopyMediaLink",
        ]
        for item in menu.items where item.identifier.map({ unwanted.contains($0.rawValue) }) == true {
            menu.removeItem(item)
        }
        while let first = menu.items.first, first.isSeparatorItem { menu.removeItem(first) }
        while let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
    }

    /// `color` as CSS, as it looks in `view`'s appearance.
    private static func css(_ color: NSColor, in view: NSView) -> String {
        var resolved = color
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB) ?? .white
        }
        return String(
            format: "rgb(%d, %d, %d)", Int(resolved.redComponent * 255), Int(resolved.greenComponent * 255),
            Int(resolved.blueComponent * 255))
    }

    // MARK: Navigation

    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        if action.shouldPerformDownload { return decisionHandler(.cancel) }
        if action.navigationType == .linkActivated {
            // A place in the page shown goes there, as in a browser.
            if let document = pages.document, PreviewPages.path(of: url).map({ $0 == document.path }) == true,
                url.fragment != nil
            {
                return decisionHandler(.allow)
            }
            decisionHandler(.cancel)
            follow(url)
            return
        }
        // The page the app loads, and the frames in it from the app; nothing else, from a form, a refresh or a frame.
        let isApps = url.scheme == PreviewPages.scheme || url.absoluteString == "about:blank"
        decisionHandler(isApps && action.navigationType == .other ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // A link that opens a window of its own (`target="_blank"`) is followed as any other.
        if action.navigationType == .linkActivated, let url = action.request.url { follow(url) }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let place = placeToRestore {
            placeToRestore = nil
            webView.evaluateJavaScript(
                "window.scrollTo(\(place.x), \(place.y))", in: nil, in: .defaultClient
            ) { _ in }
        }
        applyDrawingScale()
        onChange()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The page's process stopped (memory, a crash): the page is made again, but not again within a minute, as a
        // browser stops trying a page that stops it each time it loads. Such a page stays blank until the text changes
        // or another file is shown, rather than loading over and over for as long as it shows.
        guard let document = pages.document, let shows else { return }
        let now = ContinuousClock.now
        if let last = reloadedAfterStop, last.made == shows, now - last.at < Self.reloadAgainAfter { return }
        reloadedAfterStop = (shows, now)
        webView.load(URLRequest(url: PreviewPages.address(of: document.path, page: document.isDrawing)))
    }

    /// A link clicked: the window opens what it names, a file by its path, anything else in its app.
    private func follow(_ url: URL) {
        if let target = Self.target(of: url, shown: pages.document?.path) { onLink(target) }
    }

    /// Where a link clicked in the page at `shown` leads: a file by its path, with the place in it its address names
    /// (a heading of Markdown), or a web page, an email address or anything else the system opens. Nil for the page
    /// itself, and for an address of the page's own making (`javascript:`, `data:`, `about:`, `blob:`).
    nonisolated static func target(of url: URL, shown: DiskPath?) -> MarkdownLink? {
        if let path = PreviewPages.path(of: url) {
            let fragment = url.fragment(percentEncoded: false).flatMap { $0.isEmpty ? nil : $0 }
            return shown.map { $0 == path } == true ? nil : .disk(path: path, heading: fragment)
        }
        if url.isFileURL, let path = DiskPath(urlSpelling: url), !path.string.isEmpty {
            return .disk(path: path, heading: nil)
        }
        guard let scheme = url.scheme?.lowercased(), !["javascript", "data", "about", "blob"].contains(scheme) else {
            return nil
        }
        // `//host/path`, which a browser would ask the web for: the web page, by https.
        if scheme == PreviewPages.scheme {
            guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true), parts.host?.isEmpty == false
            else { return nil }
            parts.scheme = "https"
            return parts.url.map { .other($0) }
        }
        return .other(url)
    }
}

/// The web view of HTML's and SVG's Preview: Return is Edit, as in text being read.
final class PreviewWebView: WKWebView {
    var onEdit: () -> Void = {}
    var onMenu: (NSMenu) -> Void = { _ in }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags.isEmpty, event.charactersIgnoringModifiers == "\r" || event.charactersIgnoringModifiers == "\u{3}" {
            onEdit()
            return
        }
        super.keyDown(with: event)
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        onMenu(menu)
    }
}

/// The pages of HTML's and SVG's Preview, which the web view asks the app for by an address of its own
/// (`browsey-preview:` and the file's path): the text shown, from the viewer; what it names, from the disk.
@MainActor
final class PreviewPages: NSObject, WKURLSchemeHandler {
    nonisolated static let scheme = "browsey-preview"

    struct Document {
        let path: DiskPath
        let text: String
        let isDrawing: Bool
        /// The background behind pictures, as CSS, for a drawing.
        var background: String
    }

    /// The file shown, and its text as it is now.
    var document: Document?
    /// The loads under way, so one stopped (another page) is never answered.
    private var running: Set<ObjectIdentifier> = []
    /// The reads of a page's files from the disk, each let go of as its load stops: one still waiting its turn is
    /// never begun.
    private var reads: [ObjectIdentifier: Task<Void, Never>] = [:]
    /// The share a file is on, from the system's table (no disk is asked); nil for this Mac's own disks. A test puts
    /// its own.
    var shareOf: (DiskPath) -> DiskPath? = { path in
        MountTable.mount(holding: path, in: MountTable.list()).flatMap { $0.isLocal ? nil : $0.path }
    }

    /// What is read from the disk for a page, at most: past it a style sheet, a picture or a font isn't loaded.
    nonisolated static let resourceLimit = 64 * 1024 * 1024

    /// The address the web view loads `path` by; `page`: the app's page around a drawing.
    nonisolated static func address(of path: DiskPath, page: Bool) -> URL {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = ""
        parts.path = path.string
        if page { parts.query = "page" }
        return parts.url ?? URL(string: "\(scheme):///")!
    }

    /// The path an address of the app's names; nil for another address. Read as the file's address it stands for,
    /// by the one place a path is read from an address (`DiskPath(urlSpelling:)`): it holds the bytes it was made
    /// with, as the page's own addresses beside it do. An address with a host isn't a file's: a page's `//host/path`
    /// (a web address without its scheme, as saved pages hold) resolves beside the page to one.
    nonisolated static func path(of url: URL) -> DiskPath? {
        guard url.scheme == scheme, var parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
            (parts.host ?? "").isEmpty
        else {
            return nil
        }
        parts.scheme = "file"
        parts.query = nil
        parts.fragment = nil
        guard let file = parts.url, let path = DiskPath(urlSpelling: file), !path.string.isEmpty else { return nil }
        return path
    }

    /// Every load but the app's own is blocked; a page's own `data:` addresses (a picture written into it) are the
    /// page's.
    private static let rulesSource = """
        [{"trigger": {"url-filter": ".*"}, "action": {"type": "block"}},
         {"trigger": {"url-filter": "^\(scheme):"}, "action": {"type": "ignore-previous-rules"}},
         {"trigger": {"url-filter": "^data:"}, "action": {"type": "ignore-previous-rules"}},
         {"trigger": {"url-filter": "^about:blank"}, "action": {"type": "ignore-previous-rules"}}]
        """
    private static let compiled = Task { @MainActor in
        try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "browsey-preview-offline", encodedContentRuleList: rulesSource)
    }

    /// The rule list, once compiled; nil if it couldn't be, and then no page is loaded.
    static var rulesCompiled: WKContentRuleList? {
        get async { await compiled.value ?? nil }
    }

    /// What every page of the app's says to the web view: nothing but the app's own and `data:`, and no DNS lookups
    /// ahead of links.
    private static let headers = [
        "Content-Security-Policy":
            "default-src \(scheme): data:; style-src \(scheme): data: 'unsafe-inline'; script-src 'none'; "
            + "connect-src 'none'; form-action 'none'; frame-src \(scheme): data:",
        "X-DNS-Prefetch-Control": "off",
        "Cache-Control": "no-store",
    ]

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        guard let url = task.request.url, let path = Self.path(of: url) else {
            return task.didFailWithError(URLError(.badURL))
        }
        running.insert(id)
        if let document, path == document.path {
            if document.isDrawing, url.query == "page" {
                return answer(
                    task, url: url, Data(Self.drawingPage(for: path, background: document.background).utf8),
                    type: "text/html; charset=utf-8")
            }
            let type =
                document.isDrawing
                ? "image/svg+xml; charset=utf-8"
                : path.ext.lowercased() == ".xhtml"
                    ? "application/xhtml+xml; charset=utf-8" : "text/html; charset=utf-8"
            return answer(task, url: url, Data(document.text.utf8), type: type)
        }
        // In the Viewer's lane, as the page's own file was read: a page of many files on a share that stopped answering
        // holds at most that share's few places, never those of the folders' listings, saves and renames.
        let share = shareOf(path)
        reads[id] = Task { [weak self] in
            let read = await BlockingWork.runForViewerUnlessCancelled(on: share) { Self.read(path) }
            guard let self else { return }
            self.reads[id] = nil
            guard self.running.contains(id) else { return }
            guard let (data, type) = read ?? nil else {
                self.running.remove(id)
                return task.didFailWithError(URLError(.fileDoesNotExist))
            }
            self.answer(task, url: url, data, type: type)
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        running.remove(id)
        reads.removeValue(forKey: id)?.cancel()
    }

    private func answer(_ task: any WKURLSchemeTask, url: URL, _ data: Data, type: String) {
        guard running.remove(ObjectIdentifier(task)) != nil else { return }
        var headers = Self.headers
        headers["Content-Type"] = type
        headers["Content-Length"] = String(data.count)
        let response =
            HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)
            ?? URLResponse(url: url, mimeType: type, expectedContentLength: data.count, textEncodingName: nil)
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    /// A file a page names, and its type; nil for one that isn't there, a folder, one past `resourceLimit`, or one in
    /// iCloud only, which a page naming it doesn't bring down, as a sidecar beside a picture doesn't. A link is read as
    /// its original. Relative paths outside the page's folder (`../`) are allowed so sites and docs in subfolders can
    /// load shared style sheets, pictures and fonts; with scripts off and all network and DNS loads blocked, nothing a
    /// page reads can leave the machine.
    nonisolated static func read(_ path: DiskPath) -> (Data, String)? {
        var info = stat()
        guard stat(path.string, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        let url = path.asOnDisk().url(isDirectory: false)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
            values.isRegularFile == true, (values.fileSize ?? 0) <= resourceLimit,
            let data = try? Data(contentsOf: url, options: .mappedIfSafe)
        else { return nil }
        let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        return (data, type)
    }

    /// The app's page around a drawing: the drawing as a picture, fitted to the room on `background`, and at
    /// `--scale` of that once zoomed, centered while it is smaller than the room. The drawing's name is written into
    /// the page with its `&` encoded too: HTML would read `a&amp;b.svg` or `a&copy;.svg` as another name.
    nonisolated static func drawingPage(for path: DiskPath, background: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove("&")
        let name = path.name.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return """
            <!DOCTYPE html><html style="background: \(background)"><head><meta charset="utf-8"><style>
            html, body { margin: 0; height: 100%; }
            body { display: flex; }
            img { display: block; margin: auto; width: 100%; height: 100%; object-fit: contain; flex: none; }
            body.zoomed img { width: calc(100vw * var(--scale)); height: calc(100vh * var(--scale)); }
            </style></head><body><img src="\(name)" alt=""></body></html>
            """
    }
}
