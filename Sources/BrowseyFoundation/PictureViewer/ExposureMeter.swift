// How Auto-Adjust meters a picture's exposure, from its faces or its whole frame, and the choices that steer it
import Foundation

/// What Auto-Adjust meters a picture's exposure from: Meter Faces, Meter Whole Frame, Don't Adjust Exposure.
public enum AutoExposure: String, CaseIterable, Codable, Sendable {
    case faces, wholeFrame, off
}

/// How far metering the whole frame may darken a picture: never, only to bring clipped highlights back, or towards
/// the middle as it brightens towards it.
public enum AutoDarken: String, CaseIterable, Codable, Sendable {
    case never, toSaveHighlights, likeItBrightens
}

/// The pictures Auto-Adjust adjusts: RAWs, or RAWs, JPEGs, HEICs and TIFFs. The second's name is what Settings keeps,
/// from before TIFFs were added to it.
public enum AutoAdjustPictures: String, CaseIterable, Codable, Sendable {
    case raw, rawJPEGAndHEIC
}

/// Settings → Previews ▸ Auto-Adjust as the app's preferences keep them (`AppPreferences.viewerAutoAdjust`), read back
/// part by part, one not understood as it is at first.
public struct AutoAdjustSettings: Codable, Equatable, Sendable {
    /// The exposure chosen; nil until one is, so a later build's default reaches whoever never chose: written only once
    /// chosen.
    public var exposure: AutoExposure?
    public var darken: AutoDarken
    public var compensationThirds: Int
    public var facesMayWhitenBackground: Bool
    public var colorAndTone: Bool
    public var pictures: AutoAdjustPictures

    /// Meter Whole Frame, until Meter Faces has been tried on a wider set of people (docs/records/auto-exposure.md).
    public static let defaultExposure = AutoExposure.wholeFrame

    public init(
        exposure: AutoExposure? = nil, darken: AutoDarken = .toSaveHighlights, compensationThirds: Int = 0,
        facesMayWhitenBackground: Bool = false, colorAndTone: Bool = true, pictures: AutoAdjustPictures = .raw
    ) {
        self.exposure = exposure
        self.darken = darken
        self.compensationThirds = min(
            max(compensationThirds, AutoAdjustOptions.compensationRange.lowerBound),
            AutoAdjustOptions.compensationRange.upperBound)
        self.facesMayWhitenBackground = facesMayWhitenBackground
        self.colorAndTone = colorAndTone
        self.pictures = pictures
    }

    /// The exposure as Settings shows it: the one chosen, or the default; set, it is chosen.
    public var shownExposure: AutoExposure {
        get { exposure ?? Self.defaultExposure }
        set { exposure = newValue }
    }

    /// How Auto-Adjust works with these: with the exposure not adjusted, color and tone are, as Settings shows them
    /// (`AutoAdjustOptions.normalized`).
    public var options: AutoAdjustOptions {
        AutoAdjustOptions(
            exposure: exposure ?? Self.defaultExposure, darken: darken, compensationThirds: compensationThirds,
            facesMayWhitenBackground: facesMayWhitenBackground, colorAndTone: colorAndTone, pictures: pictures
        ).normalized
    }

    private enum CodingKeys: String, CodingKey {
        case exposure, darken, compensationThirds, facesMayWhitenBackground, colorAndTone, pictures
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AutoAdjustSettings()
        self.init(
            exposure: try? container.decode(AutoExposure.self, forKey: .exposure),
            darken: (try? container.decode(AutoDarken.self, forKey: .darken)) ?? defaults.darken,
            compensationThirds: (try? container.decode(Int.self, forKey: .compensationThirds))
                ?? defaults.compensationThirds,
            facesMayWhitenBackground: (try? container.decode(Bool.self, forKey: .facesMayWhitenBackground))
                ?? defaults.facesMayWhitenBackground,
            colorAndTone: (try? container.decode(Bool.self, forKey: .colorAndTone)) ?? defaults.colorAndTone,
            pictures: (try? container.decode(AutoAdjustPictures.self, forKey: .pictures)) ?? defaults.pictures)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(exposure, forKey: .exposure)
        try container.encode(darken, forKey: .darken)
        try container.encode(compensationThirds, forKey: .compensationThirds)
        try container.encode(facesMayWhitenBackground, forKey: .facesMayWhitenBackground)
        try container.encode(colorAndTone, forKey: .colorAndTone)
        try container.encode(pictures, forKey: .pictures)
    }

    /// A saved value read back: each part on its own, anything not understood as at first.
    public static func sanitize(_ value: JSONNode?) -> AutoAdjustSettings {
        var settings = AutoAdjustSettings()
        let record = value?.object ?? [:]
        settings.exposure = record["exposure"]?.string.flatMap(AutoExposure.init(rawValue:))
        if let darken = record["darken"]?.string.flatMap(AutoDarken.init(rawValue:)) { settings.darken = darken }
        if let number = record["compensationThirds"]?.number, let thirds = Int(exactly: number),
            AutoAdjustOptions.compensationRange.contains(thirds)
        {
            settings.compensationThirds = thirds
        }
        if let on = record["facesMayWhitenBackground"]?.bool { settings.facesMayWhitenBackground = on }
        if let on = record["colorAndTone"]?.bool { settings.colorAndTone = on }
        if let pictures = record["pictures"]?.string.flatMap(AutoAdjustPictures.init(rawValue:)) {
            settings.pictures = pictures
        }
        return settings
    }
}

/// How Auto-Adjust works, the app's, set in Settings → Previews and by the Picture menu's meter items. Whether a pane
/// uses Auto-Adjust is the pane's (`RawFilesOptions.autoAdjust`).
public struct AutoAdjustOptions: Hashable, Sendable {
    public var exposure: AutoExposure
    public var darken: AutoDarken
    /// Compensation in thirds of a stop, from -3 to 3, so two choices of one value are always equal.
    public var compensationThirds: Int
    /// Brighten faces even if the background turns white.
    public var facesMayWhitenBackground: Bool
    /// Also adjust color and tone: Core Image's own adjustment after the exposure.
    public var colorAndTone: Bool
    public var pictures: AutoAdjustPictures

    public static let compensationRange = -3...3

    /// Meter Whole Frame (Meter Faces once it has been tried on a wider set of people), darkening only to save
    /// highlights, no compensation, color and tone, RAWs.
    public init(
        exposure: AutoExposure = AutoAdjustSettings.defaultExposure, darken: AutoDarken = .toSaveHighlights,
        compensationThirds: Int = 0,
        facesMayWhitenBackground: Bool = false, colorAndTone: Bool = true, pictures: AutoAdjustPictures = .raw
    ) {
        self.exposure = exposure
        self.darken = darken
        self.compensationThirds = min(
            max(compensationThirds, Self.compensationRange.lowerBound),
            Self.compensationRange.upperBound)
        self.facesMayWhitenBackground = facesMayWhitenBackground
        self.colorAndTone = colorAndTone
        self.pictures = pictures
    }

    public var compensation: Float { Float(compensationThirds) / 3 }

    /// These as they change a picture: with the exposure not adjusted, the exposure's choices are the defaults and
    /// color and tone are adjusted, as they are then all Auto-Adjust does. So two choices that make one picture are one
    /// key, and Auto-Adjust is never on and changing nothing.
    public var normalized: AutoAdjustOptions {
        guard exposure == .off else { return self }
        let defaults = AutoAdjustOptions()
        return AutoAdjustOptions(
            exposure: .off, darken: defaults.darken, compensationThirds: 0,
            facesMayWhitenBackground: defaults.facesMayWhitenBackground, colorAndTone: true, pictures: pictures)
    }
}

/// A picture made small to be metered: the linear luminance of each pixel, row by row from the top, where 1 is white
/// and more is detail past white that a RAW can still bring back.
public struct MeterFrame: Sendable {
    public var luminance: [Float]
    public var width: Int
    public var height: Int

    public init(luminance: [Float], width: Int, height: Int) {
        self.luminance = luminance
        self.width = width
        self.height = height
    }

    /// The brightness the brightest 1% of the frame is at or above.
    public var brightest: Float {
        guard !luminance.isEmpty else { return 0 }
        let sorted = luminance.sorted()
        return sorted[Int(0.99 * Double(sorted.count - 1))]
    }
}

/// The exposure Auto-Adjust worked out for a picture, and where it came from, for the badge's tooltip.
public struct ExposureReading: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        /// Metered from this many faces.
        case faces(Int)
        case wholeFrame
        /// Don't Adjust Exposure.
        case notAdjusted
    }

    /// The stops metered, compensation left out.
    public var metered: Float
    public var compensation: Float
    public var source: Source

    public init(metered: Float, compensation: Float, source: Source) {
        self.metered = metered
        self.compensation = compensation
        self.source = source
    }

    /// The stops applied.
    public var ev: Float { metered + compensation }

    public static let notAdjusted = ExposureReading(metered: 0, compensation: 0, source: .notAdjusted)
}

/// Auto-Adjust's meter. The numbers were set by eye on the owner's pictures (docs/records/auto-exposure.md): a RAW as
/// macOS renders it is darker than the camera's JPEG, so most pictures are raised, and a raise is held back before it
/// turns more of the picture white.
public enum ExposureMeter {
    /// The log-average luminance the whole frame is brought towards, a little under middle grey.
    static let frameTarget: Float = 0.16
    /// The inside of the faces is brought towards this, a little above the frame's.
    static let faceTarget: Float = 0.20
    /// How much of the way to the target a reading goes.
    static let strength: Float = 0.7
    /// A change smaller than this, in stops, is none.
    static let deadZone: Float = 0.2
    static let lowest: Float = -1.5
    static let highest: Float = 2
    /// The faces pull the frame's exposure towards theirs by at most this share of the gap.
    static let faceWeightMost: Float = 0.75
    /// Faces covering this share of the frame pull fully; smaller ones less.
    static let faceAreaFull: Float = 0.02
    /// The faces move the frame's exposure by at most this, either way.
    static let facePullMost: Float = 1
    /// A raise may turn this much more of the frame white; for faces, this much more of the background.
    static let frameWhiteAllowance: Float = 0.02
    static let faceBackgroundWhiteAllowance: Float = 0.06
    /// Luminance from which a pixel is white.
    static let white: Float = 0.98

    /// What `frame` (and the faces found in it, `faces`) asks for under `options`. `brightest` is how far past white
    /// the brightest 1% of the picture goes, read with a RAW's headroom kept, needed only where the frame would be
    /// darkened to save highlights (`needsBrightest`); without it, nothing is darkened then.
    public static func reading(
        of frame: MeterFrame, faces: [PictureFace], options: AutoAdjustOptions, brightest: Float? = nil
    ) -> ExposureReading {
        guard options.exposure != .off, !frame.luminance.isEmpty else { return .notAdjusted }
        let sorted = frame.luminance.sorted()
        let whole = wholeFrame(sorted, darken: options.darken, brightest: brightest)
        guard options.exposure == .faces,
            let fromFaces = faceReading(
                frame, sorted: sorted, faces: faces, whole: whole, mayWhitenBackground: options.facesMayWhitenBackground
            )
        else {
            return ExposureReading(metered: whole, compensation: options.compensation, source: .wholeFrame)
        }
        return ExposureReading(metered: fromFaces, compensation: options.compensation, source: .faces(faces.count))
    }

    /// Whether `frame` would be darkened to save its highlights, so how far past white it goes must be read first.
    public static func needsBrightest(_ frame: MeterFrame, options: AutoAdjustOptions) -> Bool {
        guard options.exposure != .off, options.darken == .toSaveHighlights, !frame.luminance.isEmpty else {
            return false
        }
        return towardsTarget(frame.luminance.sorted()) < 0
    }

    /// The whole frame's exposure: its log-average brought towards the target, a raise held before more of it turns
    /// white, a darkening as `darken` says.
    static func wholeFrame(_ sorted: [Float], darken: AutoDarken, brightest: Float?) -> Float {
        let ev = towardsTarget(sorted)
        if ev > 0 {
            return finish(max(0, min(ev, raiseCap(sorted, allowance: frameWhiteAllowance))))
        }
        switch darken {
        case .never: return 0
        case .likeItBrightens: return ev
        case .toSaveHighlights:
            guard let brightest, brightest > white else { return 0 }
            return finish(max(ev, log2(white / brightest)))
        }
    }

    /// What the whole frame's middle tones ask for: its log-average brought towards the target, with no cap and no
    /// darkening rule, which a highlight clipped can't move much (its brightest 2% are left out).
    public static func middleTones(_ frame: MeterFrame) -> Float {
        frame.luminance.isEmpty ? 0 : towardsTarget(frame.luminance.sorted())
    }

    /// The whole frame brought towards the target, before any cap.
    private static func towardsTarget(_ sorted: [Float]) -> Float {
        finish(strength * log2(frameTarget / max(logAverage(sorted, trim: 0.02), 1e-4)))
    }

    /// The faces' exposure: the frame's pulled towards what the inside of the faces asks for; nil with no face, or
    /// faces too small to meter.
    static func faceReading(
        _ frame: MeterFrame, sorted: [Float], faces: [PictureFace], whole: Float, mayWhitenBackground: Bool
    ) -> Float? {
        var inside: [Float] = []
        for face in faces {
            // The middle of the face, its hair and the background around it left out.
            let box = face.box
            let left = Int(Double(frame.width) * (box.minX + 0.2 * box.width))
            let right = Int(Double(frame.width) * (box.minX + 0.8 * box.width))
            let top = Int(Double(frame.height) * (box.minY + 0.15 * box.height))
            let bottom = Int(Double(frame.height) * (box.minY + 0.85 * box.height))
            // At least a pixel of each face, none of one outside the frame.
            let (firstRow, endRow) = (max(0, top), min(frame.height, max(top + 1, bottom)))
            let (firstColumn, endColumn) = (max(0, left), min(frame.width, max(left + 1, right)))
            guard firstRow < endRow, firstColumn < endColumn else { continue }
            for row in firstRow..<endRow {
                for column in firstColumn..<endColumn {
                    inside.append(frame.luminance[row * frame.width + column])
                }
            }
        }
        guard !inside.isEmpty else { return nil }
        let insideSorted = inside.sorted()
        let faceEV = strength * log2(faceTarget / max(logAverage(insideSorted, trim: 0.05), 1e-4))
        let area = Float(min(1, faces.reduce(0) { $0 + $1.box.width * $1.box.height }))
        let weight = faceWeightMost * min(1, area / faceAreaFull)
        let pull = min(max(weight * (faceEV - whole), -facePullMost), facePullMost)
        var ev = whole + pull
        if pull > 0, ev > 0 {
            // A raise for the faces may turn more of the background white than the frame's own may, but no more of a
            // face; never below what the frame asked for.
            var capped = ev
            if !mayWhitenBackground {
                capped = min(capped, raiseCap(sorted, allowance: faceBackgroundWhiteAllowance))
            }
            capped = min(capped, raiseCap(insideSorted, allowance: frameWhiteAllowance))
            ev = max(whole, capped)
        }
        return finish(ev)
    }

    /// The log-average of `sorted`, the darkest and brightest `trim` of it left out.
    static func logAverage(_ sorted: [Float], trim: Double) -> Float {
        let count = sorted.count
        guard count > 0 else { return 0 }
        let low = Int(trim * Double(count))
        let high = min(count, max(low + 1, Int((1 - trim) * Double(count))))
        var sum = 0.0
        for index in low..<high { sum += log(Double(max(sorted[index], 1e-4))) }
        return Float(exp(sum / Double(high - low)))
    }

    /// The highest raise that turns no more than `allowance` more of `sorted` white.
    static func raiseCap(_ sorted: [Float], allowance: Float) -> Float {
        let alreadyWhite =
            Float(sorted.count - (sorted.firstIndex { $0 >= white } ?? sorted.count)) / Float(sorted.count)
        let allowed = min(1, alreadyWhite + allowance)
        let index = min(sorted.count - 1, max(0, Int(Double(1 - allowed) * Double(sorted.count - 1))))
        let at = sorted[index]
        return at > 0 ? log2(white / at) : highest
    }

    /// `ev` within the range, and none where it is too small to see.
    static func finish(_ ev: Float) -> Float {
        let ranged = min(max(ev, lowest), highest)
        return abs(ranged) < deadZone ? 0 : ranged
    }
}

extension ExposureReading {
    /// What the badge's tooltip says of a picture Auto-Adjust made: "Auto-adjusted, exposure +0.7 EV metered from 2
    /// faces", "Auto-adjusted, exposure only, +0.3 EV metered from the whole frame, −0.3 EV compensation",
    /// "Auto-adjusted, exposure not adjusted". `exposureOnly`: Also adjust color and tone was off.
    public func tooltip(exposureOnly: Bool) -> String {
        var parts = ["Auto-adjusted"]
        if exposureOnly { parts.append("exposure only") }
        let from: String
        switch source {
        case .notAdjusted:
            parts.append("exposure not adjusted")
            return parts.joined(separator: ", ")
        case .faces(let count): from = count == 1 ? "metered from 1 face" : "metered from \(count) faces"
        case .wholeFrame: from = "metered from the whole frame"
        }
        let what = exposureOnly ? "" : "exposure "
        parts.append(metered == 0 ? "\(what)unchanged, \(from)" : "\(what)\(Self.stops(metered)) \(from)")
        if compensation != 0 { parts.append("\(Self.stops(compensation)) compensation") }
        return parts.joined(separator: ", ")
    }

    /// `ev` as the tooltip says it: "+0.7 EV", "−0.3 EV".
    static func stops(_ ev: Float) -> String {
        let text = String(format: "%.1f EV", abs(ev))
        return (ev < 0 ? "−" : "+") + text
    }
}
