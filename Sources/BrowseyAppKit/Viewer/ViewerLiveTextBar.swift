import AppKit
import BrowseyFoundation

/// Full-width pane banner under the viewer's header bar while Live Text is on: shares `PaneBannerBar` chrome,
/// accent colors, typography and controls with the filter bars. Status on the left; Copy All Text link (when text is
/// found) and close button on the right.
final class ViewerLiveTextBar: PaneBannerBar {
    enum Status: Equatable {
        case scanning
        case noText
        case found(lines: Int)
    }

    private static let copiedHold: TimeInterval = 1.5

    private let symbolView = NSImageView()
    private let spinner = NSProgressIndicator()
    private let titleLabel = PaneBannerBar.titleLabel("Live Text", id: "textViewer.liveTextBar.title")
    private let statusLabel = PaneBannerBar.detailLabel(id: "textViewer.liveTextBar.status")
    let copyLink = PaneBannerBar.actionLink(
        "Copy All Text", id: "textViewer.liveTextBar.copyAll", target: nil, action: nil)
    let closeButton = NSButton()

    private(set) var status: Status?
    private(set) var isShowingCopied = false
    private var copiedWork: DispatchWorkItem?
    var onCopyAll: () -> Bool = { false }
    var onClose: () -> Void = {}
    var closeShortcut: String? {
        didSet { if closeShortcut != oldValue { updateCloseTooltip() } }
    }

    /// Whether Copy All Text shows, for a test.
    var copyButtonShown: Bool { !copyLink.isHidden }
    /// What the status text after "Live Text" says, for a test.
    var statusText: String { statusLabel.stringValue }
    /// Clicks Copy All Text, for a test.
    func pressCopyAll() { copyAllPressed(copyLink) }
    /// Clicks the close button, for a test.
    func pressClose() { closePressed(closeButton) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityIdentifier("textViewer.liveTextBar")
        setAccessibilityLabel("Live Text")

        symbolView.image = Self.symbol("text.viewfinder", "Live Text")
        symbolView.imageScaling = .scaleProportionallyDown

        spinner.style = .spinning
        spinner.controlSize = .mini
        spinner.isDisplayedWhenStopped = false
        spinner.isHidden = true

        copyLink.target = self
        copyLink.action = #selector(copyAllPressed(_:))
        copyLink.toolTip = "Copy all text found in this picture"
        copyLink.isHidden = true

        Self.configureIconButton(
            closeButton, symbol: "xmark", tip: "Turn Off Live Text", id: "textViewer.liveTextBar.close",
            target: self, action: #selector(closePressed(_:)))

        for view in [symbolView, spinner, titleLabel, statusLabel, copyLink, closeButton] as [NSView] {
            addSubview(view)
        }
        updateCloseTooltip()
        applyTheme(Theme.of(self))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    isolated deinit { copiedWork?.cancel() }

    private func updateCloseTooltip() {
        closeButton.toolTip = Tooltips.format("Turn Off Live Text", shortcutLabel: closeShortcut)
    }

    override func applyColors() {
        super.applyColors()
        let palette = theme.palette
        symbolView.contentTintColor = NSColor(palette.textSecondary)
        titleLabel.textColor = NSColor(palette.textPrimary)
        statusLabel.textColor = NSColor(palette.textSecondary)
        closeButton.contentTintColor = NSColor(palette.textSecondary)
        copyLink.applyTheme(theme)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyTheme(Theme.of(self))
    }

    private func resetCopied() {
        copiedWork?.cancel()
        copiedWork = nil
        if isShowingCopied {
            isShowingCopied = false
            copyLink.title = "Copy All Text"
        }
    }

    func show(_ next: Status?) {
        guard let next else {
            clear()
            return
        }
        if status != next { resetCopied() }
        status = next
        isHidden = false
        switch next {
        case .scanning:
            symbolView.isHidden = true
            spinner.isHidden = false
            spinner.startAnimation(nil)
            statusLabel.stringValue = "Scanning…"
            copyLink.isHidden = true
        case .noText:
            spinner.stopAnimation(nil)
            spinner.isHidden = true
            symbolView.isHidden = false
            statusLabel.stringValue = "No text"
            copyLink.isHidden = true
        case .found(let lines):
            spinner.stopAnimation(nil)
            spinner.isHidden = true
            symbolView.isHidden = false
            statusLabel.stringValue = lines == 1 ? "1 line" : "\(FormatLocale.count(lines)) lines"
            copyLink.isHidden = false
        }
        applyTheme(Theme.of(self))
        needsLayout = true
    }

    func clear() {
        guard !isHidden || status != nil else { return }
        resetCopied()
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        status = nil
        isHidden = true
    }

    override func layout() {
        super.layout()
        let gap = Self.gap
        let iconSide = Self.iconSide
        let symbolSide = Self.symbolSide
        let available = bounds.width - Self.paddingRight

        var right = available - iconSide
        placeCentered(closeButton, x: right, width: iconSide, height: iconSide)
        if !copyLink.isHidden {
            let linkSize = copyLink.preferredSize
            right -= gap + linkSize.width
            placeCentered(copyLink, x: right, width: linkSize.width, height: linkSize.height)
        }
        right -= gap

        var x = Self.paddingLeft
        placeCentered(symbolView, x: x, width: symbolSide, height: symbolSide)
        placeCentered(spinner, x: x + (symbolSide - 12) / 2, width: 12, height: 12)
        x += symbolSide + 6
        let titleWidth = max(0, min(titleLabel.textWidth, right - x))
        placeCentered(titleLabel, x: x, width: titleWidth, height: titleLabel.lineHeight)
        x += titleWidth
        let statusWidth = max(0, min(statusLabel.textWidth, right - x - gap))
        statusLabel.isHidden = statusWidth < 12
        placeCentered(statusLabel, x: x + gap, width: statusWidth, height: statusLabel.lineHeight)
    }

    @objc private func copyAllPressed(_ sender: Any?) {
        guard onCopyAll() else { return }
        copiedWork?.cancel()
        isShowingCopied = true
        copyLink.title = "Copied"
        needsLayout = true
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.copiedWork = nil
            self.isShowingCopied = false
            self.copyLink.title = "Copy All Text"
            self.needsLayout = true
        }
        copiedWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.copiedHold, execute: work)
    }

    @objc private func closePressed(_ sender: Any?) { onClose() }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            resetCopied()
            spinner.stopAnimation(nil)
        }
    }
}
