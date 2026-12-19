import BrowseyFileSystem
import BrowseyFoundation
// How a RAW is rendered: as macOS renders it, with the edits another app saved for it, or auto-adjusted
import CoreImage

/// What a RAW's rendering applies over macOS's own: the edits Lightroom or Capture One saved for it, or Auto-Adjust
/// (its metered exposure and Core Image's auto adjustment), or nothing; for a JPEG, HEIC or TIFF, Auto-Adjust or nothing.
/// Worked out once, as the picture at the screen's size is made, and kept with the file's pictures
/// (`PictureVersions.develop`): the part shown at 100% and the whole are made with the same, so zooming in shows the
/// picture zoomed, never another one.
struct RawDevelop: @unchecked Sendable {
    /// The saved edits applied, where there are some.
    let edits: FoundEdits?
    /// The auto adjustment applied, where it is.
    let auto: AutoAdjustment?
    /// The tables the edits map the picture's tones and colors through, made once.
    private let toneData: Data?
    private let colorData: Data?

    /// The cube's size: 33 on each side, as fine as Core Image's own looks are.
    static let colorDimension = 33

    static let plain = RawDevelop(edits: nil, auto: nil)

    init(edits: FoundEdits?, auto: AutoAdjustment?) {
        self.edits = edits
        self.auto = auto
        if let saved = edits?.edits, saved.changesTones {
            let tables = saved.toneTables(count: 256)
            let interleaved = zip(zip(tables.red, tables.green), tables.blue).flatMap {
                [Float($0.0), Float($0.1), Float($1)]
            }
            toneData = interleaved.withUnsafeBufferPointer { Data(buffer: $0) }
        } else {
            toneData = nil
        }
        if let saved = edits?.edits, saved.changesColors {
            colorData = saved.colorTable(dimension: Self.colorDimension).withUnsafeBufferPointer { Data(buffer: $0) }
        } else {
            colorData = nil
        }
    }

    /// What the bar's badge says was applied.
    var applied: RawApplied {
        if let edits { return .edits(edits.edits.app) }
        guard let auto else { return .nothing }
        return .auto(auto.exposure, exposureOnly: auto.filters.isEmpty)
    }

    var isPlain: Bool { edits == nil && auto == nil }

    /// The saved edits for `adjustments` of the RAW at `path`, read off the main thread: nil where Use Saved Edits is
    /// off or none are found. `sidecars` as `SavedEditsLookup.edits` takes them.
    static func savedEdits(
        ofPicture path: DiskPath, for adjustments: RawAdjustments, sidecars: [DirectoryEntry]? = nil
    ) -> FoundEdits? {
        adjustments.savedEdits ? SavedEditsLookup.edits(ofPicture: path, sidecars: sidecars) : nil
    }

    /// What the picture at `path` made for `adjustments` applies, worked out where no making of it says so: a RAW's
    /// saved edits looked for, or, with none applied and Auto-Adjust on, the adjustment found in it made `longestSide`
    /// long, as the loader makes it for the screen, with `auto`, the app's Auto-Adjust choices, `showsHDR`, the app's
    /// Show HDR photos in HDR, and `hdr`, whether the picture is shown with the light above white (a ProRAW is then
    /// adjusted in color and tone only). Off the main thread.
    static func workedOut(
        ofPicture path: DiskPath, header: PictureHeader, adjustments: RawAdjustments, longestSide: Int,
        auto: AutoAdjustOptions, showsHDR: Bool, hdr: Bool = false
    ) -> RawDevelop {
        let url = path.url(isDirectory: false)
        guard header.isRaw else {
            guard adjustments.autoAdjust, header.adjusts(auto, showsHDR: showsHDR) else { return .plain }
            return PictureReader.adjusted(url, header: header, longestSide: longestSide, auto: auto).develop
        }
        let edits = savedEdits(ofPicture: path, for: adjustments)
        guard edits == nil, adjustments.autoAdjust else { return RawDevelop(edits: edits, auto: nil) }
        return PictureReader.developed(
            url, header: header, longestSide: longestSide, hdr: hdr, edits: nil, auto: auto
        ).develop
    }

    // MARK: Rendering

    /// Sets what the RAW filter itself applies: the exposure, the white balance, sharpening and noise reduction.
    /// Before its output is read.
    func prepare(_ filter: CIRAWFilter) {
        if let auto, auto.exposureInFilter, auto.exposure.ev != 0 { filter.exposure += auto.exposure.ev }
        guard let saved = edits?.edits else { return }
        if saved.exposure != 0 { filter.exposure += Float(saved.exposure) }
        if case .temperature(let kelvin, let tint) = saved.whiteBalance {
            filter.neutralTemperature = Float(kelvin)
            filter.neutralTint = Float(tint)
        }
        func relative(_ amount: Float, _ change: Double) -> Float {
            let first = Double(amount)
            let next = change >= 0 ? first + (1 - first) * change : first * (1 + change)
            return Float(min(max(next, 0), 1))
        }
        if saved.sharpening != 0, filter.isSharpnessSupported {
            filter.sharpnessAmount = relative(filter.sharpnessAmount, saved.sharpening)
        }
        if saved.luminanceNoiseReduction != 0, filter.isLuminanceNoiseReductionSupported {
            filter.luminanceNoiseReductionAmount = relative(
                filter.luminanceNoiseReductionAmount, saved.luminanceNoiseReduction)
        }
        if saved.colorNoiseReduction != 0, filter.isColorNoiseReductionSupported {
            filter.colorNoiseReductionAmount = relative(filter.colorNoiseReductionAmount, saved.colorNoiseReduction)
        }
    }

    /// `image`, the RAW filter's output, with what is applied after the filter: the edits' tone, local contrast, color
    /// and vignette, or the auto adjustment. `scale` is the share of the picture's pixels it was rendered at, and
    /// `longestSide` the picture's longest side at all its pixels, so an adjustment that looks around each pixel
    /// covers the same part of the picture at any size.
    func apply(to image: CIImage, scale: CGFloat, longestSide: CGFloat) -> CIImage {
        if let saved = edits?.edits { return applyEdits(saved, to: image, scale: scale, longestSide: longestSide) }
        if let auto { return auto.apply(to: image) }
        return image
    }

    private func applyEdits(_ saved: SavedEdits, to image: CIImage, scale: CGFloat, longestSide: CGFloat) -> CIImage {
        let extent = image.extent
        var output = image
        // Capture One's white balance, against the camera's: gains of the channels in the working space, which is
        // linear.
        if case .gains(let red, let blue) = saved.whiteBalance, (red, blue) != (1, 1) {
            output = output.applyingFilter(
                "CIColorMatrix",
                parameters: [
                    "inputRVector": CIVector(x: red, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: blue, w: 0),
                ])
        }
        // A pixel's surroundings, at the picture's own scale.
        let pixels = longestSide * scale
        if saved.highlights < 0 || saved.shadows != 0 {
            output = output.applyingFilter(
                "CIHighlightShadowAdjust",
                parameters: [
                    "inputHighlightAmount": 1 + 0.75 * min(saved.highlights, 0),
                    "inputShadowAmount": 0.8 * saved.shadows,
                    "inputRadius": min(0.008 * longestSide, 10) * scale,
                ])
        }
        if let toneData {
            output = output.applyingFilter(
                "CIColorCurves",
                parameters: [
                    "inputCurvesData": toneData, "inputCurvesDomain": CIVector(x: 0, y: 1),
                    "inputColorSpace": Self.tablesSpace,
                ])
        }
        if saved.texture != 0 {
            output = Self.localContrast(output, radius: 0.0015 * pixels, intensity: 0.6 * saved.texture)
        }
        if saved.clarity != 0 {
            output = Self.localContrast(output, radius: 0.01 * pixels, intensity: 0.5 * saved.clarity)
        }
        if saved.vibrance != 0 {
            output = output.applyingFilter("CIVibrance", parameters: ["inputAmount": saved.vibrance])
        }
        if saved.saturation != 0 {
            output = output.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 + saved.saturation])
        }
        if let colorData {
            output = output.applyingFilter(
                "CIColorCubeWithColorSpace",
                parameters: [
                    "inputCubeDimension": Self.colorDimension, "inputCubeData": colorData,
                    "inputColorSpace": Self.tablesSpace,
                ])
        }
        if saved.vignette != 0 {
            output = output.applyingFilter(
                "CIVignetteEffect",
                parameters: [
                    kCIInputCenterKey: CIVector(x: extent.midX, y: extent.midY),
                    kCIInputRadiusKey: hypot(extent.width, extent.height) * 0.5,
                    kCIInputIntensityKey: -saved.vignette, "inputFalloff": 0.5,
                ])
        }
        return output.cropped(to: extent)
    }

    /// Local contrast at `radius`: sharpened by `CIUnsharpMask` where `intensity` is positive, and softened across
    /// mid-scale detail where negative by subtracting a band-pass difference (`blurSmall - blurLarge`), leaving fine
    /// edges intact (Core Image's `CIUnsharpMask` clamps `inputIntensity` at 0). The picture's edges carry on past it
    /// so none darkens.
    private static func localContrast(_ image: CIImage, radius: CGFloat, intensity: Double) -> CIImage {
        guard radius >= 0.5, intensity != 0 else { return image }
        if intensity > 0 {
            return image.clampedToExtent()
                .applyingFilter(
                    "CIUnsharpMask", parameters: [kCIInputRadiusKey: radius, kCIInputIntensityKey: intensity]
                )
                .cropped(to: image.extent)
        }
        let amount = min(-intensity, 1)
        let smallRadius = radius * 0.15
        let clamped = image.clampedToExtent()
        let blurLarge = clamped.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
            .cropped(to: image.extent)
        let blurSmall =
            smallRadius >= 0.5
            ? clamped.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: smallRadius])
                .cropped(to: image.extent)
            : image
        let scale: [String: Any] = [
            "inputRVector": CIVector(x: amount, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: amount, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: amount, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ]
        let addLarge = blurLarge.applyingFilter("CIColorMatrix", parameters: scale)
        let subSmall = blurSmall.applyingFilter("CIColorMatrix", parameters: scale)
        let sum = addLarge.applyingFilter("CILinearDodgeBlendMode", parameters: [kCIInputBackgroundImageKey: image])
        return subSmall.applyingFilter("CISubtractBlendMode", parameters: [kCIInputBackgroundImageKey: sum])
            .cropped(to: image.extent)
    }

    /// The space the tables are made in: gamma-encoded, as the apps' curves and HSL work.
    private static let tablesSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
}

/// What a picture shown was made with, as the bar's badge says it.
enum RawApplied: Equatable {
    case nothing
    case edits(SavedEdits.App)
    /// Auto-Adjust: the exposure it metered, and whether that was all (Also adjust color and tone off).
    case auto(ExposureReading, exposureOnly: Bool)
}

/// Auto-Adjust's adjustment of a picture: the exposure metered, and Core Image's filters and their values, worked out
/// once from the picture made at the screen's size and applied the same way to its part shown at 100% and to its
/// whole.
struct AutoAdjustment: @unchecked Sendable {
    /// The exposure metered (`ExposureMeter`).
    let exposure: ExposureReading
    /// The exposure is the RAW filter's own (`RawDevelop.prepare`), before its tone curve, where a highlight can still
    /// be brought back; for a JPEG, HEIC or TIFF it is applied to the picture decoded, first.
    let exposureInFilter: Bool
    /// Each filter's name and the values it was given, the image apart; none with Also adjust color and tone off.
    let filters: [(name: String, parameters: [String: Any])]

    /// The adjustment with `exposure`, and Core Image's filters for `image` where `colorAndTone`, with its faces looked
    /// for (their skin is balanced), and no red-eye fix; nil where it changes nothing.
    static func analyzing(
        _ image: CIImage, exposure: ExposureReading, exposureInFilter: Bool, colorAndTone: Bool
    ) -> AutoAdjustment? {
        let found = colorAndTone ? image.autoAdjustmentFilters(options: [.redEye: false]) : []
        let filters = found.map { filter in
            (
                name: filter.name,
                parameters: Dictionary(
                    uniqueKeysWithValues: filter.inputKeys.filter { $0 != kCIInputImageKey }.compactMap { key in
                        filter.value(forKey: key).map { (key, $0) }
                    })
            )
        }
        guard !filters.isEmpty || exposure.ev != 0 else { return nil }
        return AutoAdjustment(exposure: exposure, exposureInFilter: exposureInFilter, filters: filters)
    }

    /// `image` adjusted: for a JPEG, HEIC or TIFF its exposure first, then the filters.
    func apply(to image: CIImage) -> CIImage {
        guard !exposureInFilter, exposure.ev != 0 else { return applyFilters(to: image) }
        return applyFilters(to: image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: exposure.ev]))
    }

    /// `image`, made with the exposure already, with the filters alone.
    func applyFilters(to image: CIImage) -> CIImage {
        filters.reduce(image) { image, filter in image.applyingFilter(filter.name, parameters: filter.parameters) }
            .cropped(to: image.extent)
    }
}
