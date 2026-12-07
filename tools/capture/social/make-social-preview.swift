// Makes the GitHub social preview cards for Browsey (1280 x 640 PNG) into docs/social: the app icon, its name, line and
// motto on the left, a screenshot of the app on the right (docs/social/README.md says which card came from what).
//
//   OUT=social-preview-light.png SHOT=docs/screenshots/two-panes.png FIT=1 swift tools/capture/social/make-social-preview.swift
//
// SHOT is any window screenshot with its shadow, as scripts/readme-screenshots.sh takes them; FIT=1 shows the whole
// window beside the text, otherwise it runs off the right and bottom edges; THEME=dark makes a dark card.

import AppKit

let scriptDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let repo = scriptDir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let environment = ProcessInfo.processInfo.environment
// SHOT: the screenshot, from the repository (docs/screenshots/picture-viewer.png at first); OUT: the file written in
// docs/social; HEIGHT: the window's height on the canvas.
let output = repo.appendingPathComponent("docs/social")
    .appendingPathComponent(environment["OUT"] ?? "social-preview.png")

let width = 1280
let height = 640
let margin: CGFloat = 72  // left edge of the text column; GitHub crops about 40 px

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha)
}

func loadImage(_ relative: String) -> NSImage {
    let url = repo.appendingPathComponent(relative)
    guard let image = NSImage(contentsOf: url) else {
        fatalError("Cannot read \(url.path)")
    }
    return image
}

/// The image's pixel size, from its largest bitmap representation.
func pixelSize(_ image: NSImage) -> NSSize {
    let best = image.representations.max { $0.pixelsWide < $1.pixelsWide }
    guard let rep = best, rep.pixelsWide > 0 else { return image.size }
    return NSSize(width: rep.pixelsWide, height: rep.pixelsHigh)
}

guard
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
else { fatalError("Cannot make the bitmap") }
rep.size = NSSize(width: width, height: height)  // one point is one pixel

guard let context = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("No context") }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high
context.shouldAntialias = true

let canvas = NSRect(x: 0, y: 0, width: width, height: height)

// Background: a soft warm gradient from the icon's orange, kept light.
// THEME=dark: a dark card, for a dark screenshot.
let dark = environment["THEME"] == "dark"
NSGradient(colors: dark ? [color(0x1B1B1E), color(0x2A211B)] : [color(0xFFFBF6), color(0xFDEBD8)])!
    .draw(in: canvas, angle: -30)
// A faint glow of the orange behind the screenshot.
let glow = NSGradient(colors: [color(0xFF9F43, dark ? 0.16 : 0.22), color(0xFF9F43, 0)])!
glow.draw(
    fromCenter: NSPoint(x: 1010, y: 300), radius: 0,
    toCenter: NSPoint(x: 1010, y: 300), radius: 560, options: [])

// The screenshot: the picture viewer, its window running off the right and bottom edges.
// Its PNG carries the window's own shadow in a transparent border.
let shot = loadImage(environment["SHOT"] ?? "docs/screenshots/picture-viewer.png")
let shotPixels = pixelSize(shot)
// The window inside the PNG, in the PNG's pixels from the top left: where it is opaque, inside its shadow.
let windowInShot: NSRect = {
    let bitmap = NSBitmapImageRep(data: shot.tiffRepresentation!)!
    var (minX, minY, maxX, maxY) = (bitmap.pixelsWide, bitmap.pixelsHigh, 0, 0)
    for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) where bitmap.colorAt(x: x, y: y)!.alphaComponent > 0.99 {
            minX = min(minX, x)
            maxX = max(maxX, x)
            minY = min(minY, y)
            maxY = max(maxY, y)
        }
    }
    return NSRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}()
// FIT=1: the whole window, from X to 40 px short of the right edge, centred top to bottom; else it runs off the right and
// bottom edges, its top lined up with the icon.
let fits = environment["FIT"] == "1"
let windowLeft = CGFloat(Double(environment["X"] ?? (fits ? "560" : "624"))!)
let shotScale: CGFloat =
    fits
    ? (CGFloat(width) - windowLeft - 40) / windowInShot.width
    : CGFloat(Double(environment["HEIGHT"] ?? "594")!) / windowInShot.height
let windowOrigin = NSPoint(
    x: windowLeft, y: fits ? ((CGFloat(height) - windowInShot.height * shotScale) / 2).rounded() : 96)
let shotRect = NSRect(
    x: windowOrigin.x - windowInShot.minX * shotScale,
    y: CGFloat(height) - (windowOrigin.y - windowInShot.minY * shotScale) - shotPixels.height * shotScale,
    width: shotPixels.width * shotScale,
    height: shotPixels.height * shotScale)
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = dark ? color(0x000000, 0.55) : color(0x5A3214, 0.28)
shadow.shadowBlurRadius = 40
shadow.shadowOffset = NSSize(width: 0, height: -14)
shadow.set()
shot.draw(in: shotRect, from: .zero, operation: .sourceOver, fraction: 1)
NSGraphicsContext.restoreGraphicsState()

// The text column.
let ink = dark ? color(0xF5F5F7) : color(0x1F2328)
let secondary = dark ? color(0xF5F5F7, 0.66) : color(0x1F2328, 0.62)
let tertiary = dark ? color(0xF5F5F7, 0.48) : color(0x1F2328, 0.48)

func draw(_ text: String, font: NSFont, color: NSColor, baselineFromTop: CGFloat, kern: CGFloat = 0) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font, .foregroundColor: color, .kern: kern,
    ]
    let string = NSAttributedString(string: text, attributes: attributes)
    string.draw(at: NSPoint(x: margin, y: CGFloat(height) - baselineFromTop + font.descender))
    let width = string.size().width
    FileHandle.standardError.write("\(text): \(Int(margin + width)) px right edge\n".data(using: .utf8)!)
}

// The icon: its artwork fills 896 of the 1024 points, so draw it a little larger to
// line its visible edge up with the text.
let icon = loadImage("Resources/AppIcon.icns")
let iconVisible: CGFloat = 112
let iconSide = iconVisible * 1024 / 896
let iconInset = (iconSide - iconVisible) / 2
let iconTop: CGFloat = 96
icon.draw(
    in: NSRect(
        x: margin - iconInset, y: CGFloat(height) - iconTop - iconVisible - iconInset,
        width: iconSide, height: iconSide),
    from: .zero, operation: .sourceOver, fraction: 1)

draw("Browsey", font: .systemFont(ofSize: 88, weight: .bold), color: ink, baselineFromTop: 318, kern: -1.5)
draw(
    "File & Photo Browser for Mac", font: .systemFont(ofSize: 32, weight: .medium),
    color: secondary, baselineFromTop: 370, kern: -0.3)
draw(
    "See everything. Find anything.", font: .systemFont(ofSize: 32, weight: .semibold),
    color: dark ? color(0xFF9F43) : color(0xC75F12), baselineFromTop: 446, kern: -0.3)
draw(
    "Free and open source  ·  browsey.app", font: .systemFont(ofSize: 21, weight: .regular),
    color: tertiary, baselineFromTop: 548)

NSGraphicsContext.restoreGraphicsState()

// Written without an alpha channel (the image is opaque), which keeps it well under 1 MB.
guard
    let rgba = rep.cgImage,
    let opaque = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
else { fatalError("Cannot make the opaque image") }
opaque.draw(rgba, in: CGRect(x: 0, y: 0, width: width, height: height))
guard
    let flattened = opaque.makeImage(),
    let destination = CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil)
else { fatalError("Cannot write \(output.path)") }
CGImageDestinationAddImage(destination, flattened, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Cannot write \(output.path)") }
let bytes = (try? FileManager.default.attributesOfItem(atPath: output.path)[.size] as? Int) ?? 0
print("Wrote \(output.path) (\(bytes / 1024) KB)")
