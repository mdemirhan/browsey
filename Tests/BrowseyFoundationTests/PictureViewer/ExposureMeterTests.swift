// Auto-Adjust's meter: the whole frame, the faces, darkening, compensation and the choices that steer them
import Foundation
import Testing

@testable import BrowseyFoundation

@Suite struct ExposureMeterTests {
    private let side = 100

    /// A frame `side` square at `level`, with `box` (shares from the top left) at `inside`.
    private func frame(_ level: Float, box: CGRect? = nil, inside: Float = 0) -> MeterFrame {
        var luminance = [Float](repeating: level, count: side * side)
        if let box {
            for row in 0..<side {
                for column in 0..<side
                where box.contains(CGPoint(x: (Double(column) + 0.5) / 100, y: (Double(row) + 0.5) / 100)) {
                    luminance[row * side + column] = inside
                }
            }
        }
        return MeterFrame(luminance: luminance, width: side, height: side)
    }

    private func options(
        _ exposure: AutoExposure = .wholeFrame, darken: AutoDarken = .toSaveHighlights, thirds: Int = 0,
        whiten: Bool = false
    ) -> AutoAdjustOptions {
        AutoAdjustOptions(
            exposure: exposure, darken: darken, compensationThirds: thirds, facesMayWhitenBackground: whiten)
    }

    @Test func aDarkFrameIsRaisedPartOfTheWay() {
        let reading = ExposureMeter.reading(of: frame(0.04), faces: [], options: options())
        // 0.04 is two stops under the target; 70% of the way.
        #expect(abs(reading.ev - 1.4) < 0.01)
        #expect(reading.source == .wholeFrame)
    }

    @Test func aFrameNearTheTargetIsLeftAlone() {
        #expect(ExposureMeter.reading(of: frame(0.15), faces: [], options: options()).ev == 0)
    }

    @Test func aRaiseStopsBeforeMoreOfTheFrameTurnsWhite() {
        // 5% bright, the rest dark: the raise the dark asks for would turn the bright part white.
        let reading = ExposureMeter.reading(
            of: frame(0.04, box: CGRect(x: 0, y: 0, width: 1, height: 0.05), inside: 0.6), faces: [],
            options: options())
        #expect(abs(reading.ev - log2(0.98 / 0.6)) < 0.01)
    }

    @Test func aBrightFrameDarkensAsDarkenSays() {
        let bright = frame(0.5)
        let likeIt = 0.7 * log2(Float(0.16) / 0.5)
        #expect(ExposureMeter.reading(of: bright, faces: [], options: options(darken: .never)).ev == 0)
        #expect(
            abs(ExposureMeter.reading(of: bright, faces: [], options: options(darken: .likeItBrightens)).ev - likeIt)
                < 0.01)
        let save = options(darken: .toSaveHighlights)
        #expect(ExposureMeter.needsBrightest(bright, options: save))
        #expect(!ExposureMeter.needsBrightest(bright, options: options(darken: .never)))
        // Not read yet, or nothing past white: not darkened.
        #expect(ExposureMeter.reading(of: bright, faces: [], options: save).ev == 0)
        #expect(ExposureMeter.reading(of: bright, faces: [], options: save, brightest: 0.9).ev == 0)
        // Highlights a stop past white: brought back to white.
        #expect(abs(ExposureMeter.reading(of: bright, faces: [], options: save, brightest: 1.96).ev + 1) < 0.01)
        // Far past white: no further than Like It Brightens.
        #expect(abs(ExposureMeter.reading(of: bright, faces: [], options: save, brightest: 8).ev - likeIt) < 0.01)
    }

    @Test func aDarkFrameNeedsNoBrightest() {
        #expect(!ExposureMeter.needsBrightest(frame(0.04), options: options()))
    }

    @Test func aBacklitFaceIsRaisedAsFarAsTheBackgroundAllows() {
        let box = CGRect(x: 0.3, y: 0.3, width: 0.32, height: 0.32)
        let backlit = frame(0.6, box: box, inside: 0.03)
        let face = PictureFace(box: box)
        let held = ExposureMeter.reading(of: backlit, faces: [face], options: options(.faces))
        #expect(held.source == .faces(1))
        // Held where 6% more of the background would turn white.
        #expect(abs(held.ev - log2(0.98 / 0.6)) < 0.01)
        // Let to whiten the background, the faces' pull goes its whole stop.
        let whitened = ExposureMeter.reading(of: backlit, faces: [face], options: options(.faces, whiten: true))
        #expect(abs(whitened.ev - 1) < 0.01)
        // The whole frame alone would not raise it.
        #expect(ExposureMeter.reading(of: backlit, faces: [face], options: options(.wholeFrame)).ev == 0)
    }

    @Test func aBrightFaceIsBroughtDownEvenWhenTheFrameNeverDarkens() {
        let box = CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5)
        let portrait = frame(0.1, box: box, inside: 0.6)
        let whole = ExposureMeter.reading(of: portrait, faces: [], options: options(darken: .never))
        let faced = ExposureMeter.reading(
            of: portrait, faces: [PictureFace(box: box)], options: options(.faces, darken: .never))
        #expect(faced.ev < whole.ev)
        #expect(whole.ev - faced.ev <= 1.001)
    }

    @Test func aRaiseForFacesNeverTurnsMoreOfAFaceWhite() {
        // Half the face near white, half dark: its log-average asks for a raise, which would turn the bright half
        // white.
        let box = CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)
        var split = frame(0.15)
        for row in 0..<side {
            for column in 0..<side where box.contains(CGPoint(x: Double(column) / 100, y: Double(row) / 100)) {
                split.luminance[row * side + column] = column % 2 == 0 ? 0.9 : 0.01
            }
        }
        let whole = ExposureMeter.reading(of: split, faces: [], options: options())
        let faced = ExposureMeter.reading(of: split, faces: [PictureFace(box: box)], options: options(.faces))
        #expect(faced.ev == whole.ev)
    }

    @Test func noFaceOrAFaceOutsideTheFrameMetersTheWholeFrame() {
        let dark = frame(0.04)
        let whole = ExposureMeter.reading(of: dark, faces: [], options: options(.wholeFrame))
        let none = ExposureMeter.reading(of: dark, faces: [], options: options(.faces))
        let outside = ExposureMeter.reading(
            of: dark, faces: [PictureFace(box: CGRect(x: 1.5, y: 1.5, width: 0.1, height: 0.1))],
            options: options(.faces))
        #expect(none == whole)
        #expect(outside == whole)
    }

    @Test func compensationIsAddedLastWhateverTheMeterDid() {
        // In the dead zone, the meter changes nothing; compensation still applies.
        let near = ExposureMeter.reading(of: frame(0.15), faces: [], options: options(thirds: 1))
        #expect(near.metered == 0 && abs(near.ev - 1.0 / 3) < 0.001)
        // At the top of the range, compensation goes past it.
        let darkest = ExposureMeter.reading(of: frame(0.0001), faces: [], options: options(thirds: 3))
        #expect(darkest.metered == 2 && darkest.ev == 3)
    }

    @Test func dontAdjustExposureMetersNothingAndAddsNoCompensation() {
        let reading = ExposureMeter.reading(of: frame(0.04), faces: [], options: options(.off, thirds: 3))
        #expect(reading == .notAdjusted && reading.ev == 0)
        #expect(!ExposureMeter.needsBrightest(frame(0.5), options: options(.off)))
    }

    @Test func optionsWithoutExposureAreOneKey() {
        let one = AutoAdjustOptions(
            exposure: .off, darken: .never, compensationThirds: 2, facesMayWhitenBackground: true, colorAndTone: false,
            pictures: .rawJPEGAndHEIC)
        let other = AutoAdjustOptions(exposure: .off, pictures: .rawJPEGAndHEIC)
        #expect(one.normalized == other.normalized)
        #expect(one.normalized.colorAndTone)
        let faces = AutoAdjustOptions(darken: .never, colorAndTone: false)
        #expect(faces.normalized == faces)
    }

    // Exposure Off makes color and tone on, as Settings shows it, whatever was chosen for them.
    @Test func theSettingsChoicesAreTakenAsTheyChangeAPicture() {
        let off = AutoAdjustSettings(exposure: .off, compensationThirds: 2, colorAndTone: false)
        #expect(off.options.colorAndTone && off.options.compensationThirds == 0)
        #expect(!AutoAdjustSettings(exposure: .faces, colorAndTone: false).options.colorAndTone)
        // Never chosen: the default, Whole Frame until Meter Faces has been tried more widely.
        #expect(AutoAdjustSettings().options.exposure == .wholeFrame && AutoAdjustSettings().exposure == nil)
    }

    // A saved compensation read back: whole thirds within a stop, else none; a number past any integer doesn't stop
    // the app.
    @Test func aSavedCompensationIsReadBackOnlyAsWholeThirds() {
        func read(_ number: Double) -> Int {
            AutoAdjustSettings.sanitize(.object(["compensationThirds": .number(number)])).compensationThirds
        }
        #expect(read(-2) == -2 && read(3) == 3)
        #expect(read(1.5) == 0 && read(4) == 0 && read(1e30) == 0 && read(-.infinity) == 0 && read(.nan) == 0)
    }

    // What the middle tones ask for hardly moves with a highlight clipped: its brightest 2% are left out.
    @Test func theMiddleTonesAreNotMovedByAClippedHighlight() {
        let sky = CGRect(x: 0, y: 0, width: 1, height: 0.05)
        let clipped = ExposureMeter.middleTones(frame(0.03, box: sky, inside: 0.255))
        let kept = ExposureMeter.middleTones(frame(0.03, box: sky, inside: 0.5))
        #expect(abs(clipped - kept) < 0.1, "\(clipped) vs \(kept)")
    }

    @Test func compensationIsKeptToAStopEitherWay() {
        #expect(AutoAdjustOptions(compensationThirds: 7).compensationThirds == 3)
        #expect(AutoAdjustOptions(compensationThirds: -9).compensationThirds == -3)
        #expect(AutoAdjustOptions(compensationThirds: -2).compensation == -2.0 / 3)
    }
}

@Suite struct ExposureReadingTooltipTests {
    @Test func itSaysTheExposureAndWhereItWasMeteredFrom() {
        #expect(
            ExposureReading(metered: 0.66, compensation: 0, source: .faces(2)).tooltip(exposureOnly: false)
                == "Auto-adjusted, exposure +0.7 EV metered from 2 faces")
        #expect(
            ExposureReading(metered: 0.3, compensation: -1.0 / 3, source: .wholeFrame).tooltip(exposureOnly: true)
                == "Auto-adjusted, exposure only, +0.3 EV metered from the whole frame, −0.3 EV compensation")
        #expect(
            ExposureReading(metered: 0, compensation: 0, source: .faces(1)).tooltip(exposureOnly: false)
                == "Auto-adjusted, exposure unchanged, metered from 1 face")
        #expect(ExposureReading.notAdjusted.tooltip(exposureOnly: false) == "Auto-adjusted, exposure not adjusted")
    }
}
