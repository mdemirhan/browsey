import BrowseyFoundation
// The turns sidecars give RAWs, for the pictures made of them: a RAW turned in Lightroom shows turned
import CoreGraphics
import Darwin
import Foundation
import os

/// The turns sidecars give RAWs (`PreviewFacts.sidecarTurn`), as their facts are read, by path: the Previews view's
/// pictures of them are made turned, and kept on disk with the turn, so only a new turn makes one again. Only RAWs a
/// sidecar turns are in it, a few bytes each. Shared between the main thread, which learns the turns, and the threads
/// that make the pictures.
public final class SidecarTurns: Sendable {
    private let turns = OSAllocatedUnfairLock(initialState: [DiskPath: UInt8]())

    public init() {}

    /// The turn of the picture at `path`, an EXIF orientation 1 to 8; nil where no sidecar turns it.
    public func turn(ofPath path: String) -> UInt8? {
        turns.withLock { $0[DiskPath(path)] }
    }

    /// Takes in the turn of the picture at `path` (nil for none), and says whether it differs from the one known.
    @discardableResult
    public func set(_ turn: UInt8?, forPath path: String) -> Bool {
        let key = DiskPath(path)
        let usable = turn.flatMap { (1...8).contains($0) ? $0 : nil }
        return turns.withLock {
            guard $0[key] != usable else { return false }
            $0[key] = usable
            return true
        }
    }

    /// Forgets every turn (a test's start).
    public func removeAll() {
        turns.withLock { $0.removeAll() }
    }
}

/// The pictures of the views that read no facts (the Icons view's, the filmstrip's, the Info panel's): Quick Look's,
/// as ever, but for a RAW a sidecar beside it turns, which Quick Look doesn't know of: that one is made by ImageIO,
/// turned (`XMPLookup.turn`).
public struct SidecarTurnedRenderer: PreprobedThumbnailRendering {
    private let base: any ThumbnailRendering
    private let turned: PicturePreviewRenderer
    private let turn: @Sendable (String) -> UInt8?

    public init(
        base: any ThumbnailRendering = QuickLookThumbnailRenderer(),
        turn: @escaping @Sendable (String) -> UInt8? = { XMPLookup.turn(ofPicture: $0) }
    ) {
        self.base = base
        self.turn = turn
        turned = PicturePreviewRenderer(quickLook: base, turn: turn)
    }

    public func renderThumbnail(path: String, size: Int) async -> ThumbnailPicture? {
        await renderThumbnail(path: path, size: size, shownIn: nil)
    }

    public func renderThumbnail(path: String, size: Int, shownIn screen: ScreenColorSpace?) async -> ThumbnailPicture? {
        let turn = self.turn
        guard PicturePreviewRenderer.isRaw(extension: String(NodePath.extname(path).dropFirst())) else {
            return await base.renderThumbnail(path: path, size: size, shownIn: screen)
        }
        // No longer wanted by the time its sidecars' turn would be read: nothing is read or drawn.
        guard let turned = await BlockingWork.runUnlessCancelled({ turn(path) }) else { return nil }
        guard let turned else { return await base.renderThumbnail(path: path, size: size, shownIn: screen) }
        // Made with the turn just found, not looked for again.
        return await self.turned.renderThumbnail(path: path, size: size, shownIn: screen, knownTurn: turned)
    }

    func renderThumbnail(
        path: String, size: Int, shownIn screen: ScreenColorSpace?, probe: ThumbnailFileProbe
    ) async -> ThumbnailPicture? {
        let turn = self.turn
        if !PicturePreviewRenderer.isRaw(extension: String(NodePath.extname(path).dropFirst())) {
            if let preprobed = base as? any PreprobedThumbnailRendering {
                return await preprobed.renderThumbnail(path: path, size: size, shownIn: screen, probe: probe)
            }
            return await base.renderThumbnail(path: path, size: size, shownIn: screen)
        }
        // The turn found for the file's version, else looked for now.
        let found: UInt8?
        if let known = probe.sidecarTurn {
            found = known
        } else {
            guard let looked = await BlockingWork.runUnlessCancelled({ turn(path) }) else { return nil }
            found = looked
        }
        guard let found else {
            if let preprobed = base as? any PreprobedThumbnailRendering {
                return await preprobed.renderThumbnail(path: path, size: size, shownIn: screen, probe: probe)
            }
            return await base.renderThumbnail(path: path, size: size, shownIn: screen)
        }
        return await turned.renderThumbnail(path: path, size: size, shownIn: screen, knownTurn: found)
    }

    /// The version of a file's picture: its own, and for a RAW a sidecar turns, the turn, so a new turn makes its
    /// picture again and a sidecar rewritten with the same turn doesn't.
    public static func version(ofPath path: String) -> String? {
        guard let version = FileThumbnailService.fileVersion(ofPath: path) else { return nil }
        return appendingTurn(to: version, path: path)
    }

    /// Same as `version(ofPath:)`, reusing an already-completed `stat` to avoid a second syscall, with the turn found
    /// for it, which its picture is then made with rather than looked for again (a look a share answers slowly).
    public static func version(ofPath path: String, stat info: stat) -> ThumbnailVersion {
        let version = FileThumbnailService.fileVersion(of: info)
        guard PicturePreviewRenderer.isRaw(extension: String(NodePath.extname(path).dropFirst())) else {
            return ThumbnailVersion(version)
        }
        let turn = XMPLookup.turn(ofPicture: path)
        return ThumbnailVersion(turn.map { "\(version):turn\($0)" } ?? version, sidecarTurn: .some(turn))
    }

    private static func appendingTurn(to version: String, path: String) -> String {
        guard PicturePreviewRenderer.isRaw(extension: String(NodePath.extname(path).dropFirst())),
            let turn = XMPLookup.turn(ofPicture: path)
        else { return version }
        return "\(version):turn\(turn)"
    }
}

/// A picture turned as an EXIF orientation says, drawn anew: what ImageIO's own transform does to a picture of that
/// orientation, for a turn that comes from elsewhere (a sidecar).
public enum PictureTurn {
    /// `image`, stored as its file holds it, shown as `orientation` (1 to 8) says; nil where it can't be drawn. In 8
    /// bits a color, which a preview or a camera's JPEG has; `keepingDepth`, a picture of more (a 16-bit TIFF or PNG)
    /// is turned in 16, so a copy of its own pixels keeps them. A float picture is turned in 8 bits either way, as a
    /// PNG of it is written in 8 (`PictureAreaCopy.clipboardPNG`).
    public static func turned(_ image: CGImage, orientation: UInt8, keepingDepth: Bool = false) -> CGImage? {
        guard (1...8).contains(orientation) else { return nil }
        if orientation == 1 { return image }
        let (width, height) = size(of: image, turned: orientation)
        let space =
            image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        func context(bits: Int) -> CGContext? {
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: bits, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        let deep = keepingDepth && image.bitsPerComponent > 8 && !image.bitmapInfo.contains(.floatComponents)
        guard let context = (deep ? context(bits: 16) : nil) ?? context(bits: 8) else { return nil }
        draw(image, orientation: orientation, in: context)
        return context.makeImage()
    }

    /// `image` drawn upright as `orientation` (1 to 8; any other taken as 1) says, in `space` at 8 bits a colour,
    /// premultiplied RGBA: drawn whatever its orientation, so a picture ImageIO decodes only as it is drawn (a part cut
    /// from a JPEG) is decoded here, once, and only as much of it as that takes. Nil where it can't be drawn.
    public static func drawn(_ image: CGImage, orientation: UInt8, in space: CGColorSpace) -> CGImage? {
        let turn = (1...8).contains(orientation) ? orientation : 1
        let (width, height) = size(of: image, turned: turn)
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setBlendMode(.copy)
        draw(image, orientation: turn, in: context)
        return context.makeImage()
    }

    /// The width and height of `image` turned as `orientation` says.
    private static func size(of image: CGImage, turned orientation: UInt8) -> (Int, Int) {
        orientation >= 5 ? (image.height, image.width) : (image.width, image.height)
    }

    /// Draws `image` into `context`, a canvas of its size turned as `orientation` (1 to 8) says, upright.
    private static func draw(_ image: CGImage, orientation: UInt8, in context: CGContext) {
        let (w, h) = (CGFloat(image.width), CGFloat(image.height))
        // In Core Graphics' coordinates, y up: where the stored picture's points go on the canvas.
        let transform: CGAffineTransform =
            switch orientation {
            case 1: .identity
            case 2: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)
            case 3: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: w, ty: h)
            case 4: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
            // Mirrored and turned a quarter left: the top left corner stays, the top right goes to the bottom left.
            case 5: CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: h, ty: w)
            // A quarter right: the top left corner goes to the top right.
            case 6: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: w)
            // Mirrored and turned a quarter right: the top left corner goes to the bottom right.
            case 7: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
            // A quarter left: the top left corner goes to the bottom left.
            default: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: h, ty: 0)
            }
        context.concatenate(transform)
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
}
