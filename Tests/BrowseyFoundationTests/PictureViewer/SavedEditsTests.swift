// The edits Lightroom and Capture One save for a RAW, read as the viewer applies them, and the tables they make
import Foundation
import Testing

@testable import BrowseyFoundation

@Suite struct SavedEditsTests {
    private func crs(_ values: [String: String], lists: [String: [String]] = [:]) -> [XMPProperty] {
        values.map { XMPProperty(namespace: XMPNamespace.cameraRaw, name: $0.key, value: $0.value) }
            + lists.map { XMPProperty(namespace: XMPNamespace.cameraRaw, name: $0.key, values: $0.value) }
    }

    // MARK: Lightroom

    // Lightroom's sliders come in on one scale, -1...1, the exposure in stops; As Shot keeps the camera's white
    // balance, whatever temperature Lightroom notes beside it.
    @Test func lightroomsSlidersComeInOnOneScale() throws {
        let edits = try #require(
            SavedEdits.adobe(
                crs([
                    "ProcessVersion": "15.4", "WhiteBalance": "As Shot", "Temperature": "4100", "Tint": "-3",
                    "Exposure2012": "+0.40", "Contrast2012": "0", "Highlights2012": "-50", "Shadows2012": "+20",
                    "Vibrance": "+40", "Saturation": "+25", "Sharpness": "40", "ColorNoiseReduction": "25",
                ])))
        // No app named: Camera Raw's settings, whichever of Adobe's apps saved them.
        #expect(edits.app == .cameraRaw)
        #expect(abs(edits.exposure - 0.4) < 1e-9)
        #expect(edits.whiteBalance == nil)
        #expect(edits.highlights == -0.5 && edits.shadows == 0.2 && edits.vibrance == 0.4 && edits.saturation == 0.25)
        // Lightroom's first values: no change of sharpening or noise reduction.
        #expect(edits.sharpening == 0 && edits.colorNoiseReduction == 0)
    }

    // Whose a packet's develop settings are is told by the last of Adobe's apps its history says saved it, or else by
    // its creator: Lightroom's (Classic or the newer app), or Camera Raw's for Photoshop's, Bridge's, or none named.
    @Test func thePacketsAppSaysWhoseSettingsTheyAre() throws {
        func app(_ creatorTool: String, savedBy: [String] = []) throws -> SavedEdits.App {
            let creator = XMPProperty(namespace: XMPNamespace.xmp, name: "CreatorTool", value: creatorTool)
            return try #require(SavedEdits.adobe(crs(["Exposure2012": "+1.00"]) + [creator], savedBy: savedBy)).app
        }
        #expect(try app("Adobe Photoshop Lightroom Classic 13.0 (Macintosh)") == .lightroom)
        #expect(try app("Adobe Photoshop Lightroom 9.0 (iOS)") == .lightroom)
        #expect(try app("Adobe Photoshop Camera Raw 16.0 (Macintosh)") == .cameraRaw)
        #expect(try app("Adobe Photoshop 25.0 (Macintosh)") == .cameraRaw)
        #expect(try app("") == .cameraRaw)
        // Lightroom leaves the camera's creator in a RAW's sidecar; its history names it.
        #expect(try app("Ver.1.02") == .cameraRaw)
        #expect(try app("Ver.1.02", savedBy: ["Adobe Photoshop Lightroom Classic 13.0.1 (Windows)"]) == .lightroom)
        #expect(try app("Adobe Photoshop Lightroom 6.0", savedBy: ["Adobe Photoshop Camera Raw 16.0"]) == .cameraRaw)
        #expect(try app("Ver.1.02", savedBy: ["Adobe Bridge 2024", "Photo Mechanic 6"]) == .cameraRaw)
        #expect(try app("Ver.1.02", savedBy: ["Adobe Photoshop Lightroom 6.0", "Photo Mechanic 6"]) == .lightroom)
        // A CreatorTool in another namespace is not the packet's app.
        let other = XMPProperty(namespace: "http://example.com/other/", name: "CreatorTool", value: "Lightroom")
        #expect(SavedEdits.adobe(crs(["Exposure2012": "+1.00"]) + [other])?.app == .cameraRaw)
        #expect(SavedEdits.App.lightroom.shortName == "LR" && SavedEdits.App.cameraRaw.shortName == "ACR")
        #expect(SavedEdits.App.captureOne.shortName == "C1")
    }

    // A white balance chosen is applied as Lightroom keeps it, in kelvins and a tint; one out of reason isn't.
    @Test func aWhiteBalanceChosenIsAppliedInKelvins() throws {
        let custom = try #require(
            SavedEdits.adobe(crs(["WhiteBalance": "Custom", "Temperature": "5200", "Tint": "+12"])))
        #expect(custom.whiteBalance == .temperature(kelvin: 5200, tint: 12))
        #expect(SavedEdits.adobe(crs(["WhiteBalance": "Custom", "Temperature": "99"])) == nil)
    }

    // A packet with no develop settings, or with only Lightroom's first values, is no edits: Auto-Adjust may apply.
    @Test func onlyFirstValuesAreNoEdits() {
        #expect(SavedEdits.adobe([XMPProperty(namespace: XMPNamespace.xmp, name: "Rating", value: "3")]) == nil)
        #expect(
            SavedEdits.adobe(
                crs([
                    "WhiteBalance": "As Shot", "Temperature": "5000", "Exposure2012": "0.00", "Contrast2012": "0",
                    "Sharpness": "40", "LuminanceSmoothing": "0", "ColorNoiseReduction": "25",
                ])) == nil)
    }

    // An earlier process's Contrast starts at 25, and its Recovery and Fill Light are what Highlights and Shadows
    // took over from.
    @Test func anEarlierProcessIsReadAsItsOwn() throws {
        let edits = try #require(
            SavedEdits.adobe(
                crs(["Exposure": "-0.5", "Contrast": "50", "HighlightRecovery": "40", "FillLight": "30"])))
        #expect(edits.exposure == -0.5 && edits.contrast == 0.25 && edits.highlights == -0.4 && edits.shadows == 0.3)
        #expect(SavedEdits.adobe(crs(["Contrast": "25"])) == nil)
    }

    // The point curves, 0...255 in Lightroom, come in 0...1; the HSL bands, the grading and black and white too.
    @Test func curvesBandsAndGradingComeIn() throws {
        let edits = try #require(
            SavedEdits.adobe(
                crs(
                    [
                        "SaturationAdjustmentBlue": "-100", "HueAdjustmentRed": "+50", "ConvertToGrayscale": "True",
                        "ColorGradeShadowHue": "220", "ColorGradeShadowSat": "40",
                    ],
                    lists: ["ToneCurvePV2012": ["0, 0", "64, 50", "192, 210", "255, 255"]])))
        #expect(edits.curve.points.count == 4 && abs(edits.curve.points[1].y - 50.0 / 255) < 1e-9)
        #expect(edits.bands[.blue] == SavedEdits.BandShift(saturation: -1))
        #expect(edits.bands[.red]?.hue == 15)
        #expect(edits.grayscale)
        #expect(edits.grading.shadows == SavedEdits.Tint(hue: 220, saturation: 0.4))
        #expect(edits.changesTones && edits.changesColors)
        // Shadows and highlights fall back to SplitToning independently when only one uses ColorGrade.
        let mixed = try #require(
            SavedEdits.adobe(
                crs([
                    "ColorGradeShadowHue": "200", "ColorGradeShadowSat": "30",
                    "SplitToningHighlightHue": "40", "SplitToningHighlightSaturation": "50",
                ])))
        #expect(mixed.grading.shadows == SavedEdits.Tint(hue: 200, saturation: 0.3))
        #expect(mixed.grading.highlights == SavedEdits.Tint(hue: 40, saturation: 0.5))
    }

    // Values past an app's ends are brought to them; one that isn't a number says nothing.
    @Test func valuesPastTheEndsAreBroughtToThem() throws {
        let edits = try #require(
            SavedEdits.adobe(crs(["Exposure2012": "+9", "Vibrance": "400", "Saturation": "lots"])))
        #expect(edits.exposure == 5 && edits.vibrance == 1 && edits.saturation == 0)
        #expect(SavedEdits.relative(150, first: 40, most: 150) == 1)
        #expect(SavedEdits.relative(0, first: 40, most: 150) == -1)
        #expect(SavedEdits.relative(20, first: 40, most: 150) == -0.5)
    }

    // MARK: Capture One

    private func cos(defaults: [String: String], adjusted: [String: String]?, layer: [String: String] = [:]) -> Data {
        func elements(_ values: [String: String]) -> String {
            values.sorted { $0.key < $1.key }.map { #"<E K="\#($0.key)" V="\#($0.value)" />"# }.joined(separator: "\n")
        }
        let al = adjusted.map { "<AL>\n\(elements($0))\n</AL>" } ?? "<AL />"
        let la = layer.isEmpty ? "" : "<LA>\n\(elements(layer))\n</LA>"
        return Data(
            """
            <?xml version="1.0"?>
            <IMG>
            <E K="Author" V="16.9.0.10 Pro Mac" />
            <E K="Exposure" V="3" />
            <VAR Engine="1300">
            <DL>
            \(elements(defaults))
            </DL>
            \(al)
            \(la)
            </VAR>
            </IMG>
            """.utf8)
    }

    // A picture given no adjustments (an empty AL: Capture One wrote the file on seeing it) has no edits.
    @Test func capturOnesPictureGivenNoAdjustmentsHasNoEdits() {
        #expect(SavedEdits.captureOne(cos(defaults: ["Contrast": "3", "Exposure": "0"], adjusted: nil)) == nil)
        #expect(SavedEdits.captureOne(cos(defaults: ["Contrast": "3"], adjusted: ["Contrast": "3"])) == nil)
        // Only what isn't applied (a crop, a turn): no edits either.
        #expect(SavedEdits.captureOne(cos(defaults: [:], adjusted: ["Crop": "10;10;20;20", "Rotation": "90"])) == nil)
        #expect(SavedEdits.captureOne(Data("not a settings file".utf8)) == nil)
        #expect(SavedEdits.captureOne(Data("<?xml version=\"1.0\"?><Other/>".utf8)) == nil)
    }

    // Each adjustment given is a change from where Capture One started it; the image's own metadata and its layers
    // are left out.
    @Test func captureOnesAdjustmentsAreChangesFromItsStart() throws {
        let edits = try #require(
            SavedEdits.captureOne(
                cos(
                    defaults: ["Contrast": "3", "Exposure": "0.2", "Saturation": "0"],
                    adjusted: ["Contrast": "28", "Exposure": "-0.3", "Saturation": "25", "Clarity": "-20"],
                    layer: ["Exposure": "2", "Saturation": "-100"])))
        #expect(edits.app == .captureOne)
        #expect(abs(edits.exposure - -0.5) < 1e-9)
        #expect(edits.contrast == 0.5 && edits.saturation == 0.25 && edits.clarity == -0.2)
    }

    // Its white balance is the multipliers given over those it started from (the camera's), as gains of red and
    // blue; its levels' last values and its curves are the tones'.
    @Test func captureOnesWhiteBalanceLevelsAndCurves() throws {
        let edits = try #require(
            SavedEdits.captureOne(
                cos(
                    defaults: ["WhiteBalance": "2.0;1;1.5", "Highlight": "1;1;1;1", "Shadow": "0;0;0;0"],
                    adjusted: [
                        "WhiteBalance": "2.2;1;1.2", "Highlight": "1;1;1;0.9", "Shadow": "0;0;0;0.05",
                        "GradationCurve": "0,0;0.3,0.25;0.75,0.8;1,1",
                    ])))
        guard case .gains(let red, let blue) = edits.whiteBalance else {
            Issue.record("no gains")
            return
        }
        #expect(abs(red - 1.1) < 1e-9 && abs(blue - 0.8) < 1e-9)
        #expect(edits.whitePoint == 0.9 && edits.blackPoint == 0.05)
        #expect(edits.curve.points.map(\.x) == [0, 0.3, 0.75, 1])
    }

    // Capture One's HDR sliders run -100...100 (negative darkens, positive brightens), and sharpening and noise
    // reduction are measured against the camera- and ISO-specific defaults in DL.
    @Test func captureOnesHDRSignsAndDetailDefaultsFollowDL() throws {
        let hdr = try #require(
            SavedEdits.captureOne(
                cos(
                    defaults: [
                        "HighlightRecoveryEx": "0", "ShadowRecovery": "0", "WhiteRecovery": "0", "BlackRecovery": "0",
                    ],
                    adjusted: [
                        "HighlightRecoveryEx": "-80", "ShadowRecovery": "-30", "WhiteRecovery": "15",
                        "BlackRecovery": "10",
                    ])))
        #expect(abs(hdr.highlights - -0.8) < 1e-9 && abs(hdr.shadows - -0.3) < 1e-9)
        #expect(abs(hdr.whites - 0.15) < 1e-9 && abs(hdr.blacks - 0.1) < 1e-9)
        // Unchanged from DL's NrAmount = 20 is no edit; raised to 60 is +0.5 toward 100.
        #expect(SavedEdits.captureOne(cos(defaults: ["NrAmount": "20"], adjusted: ["NrAmount": "20"])) == nil)
        let detail = try #require(
            SavedEdits.captureOne(
                cos(
                    defaults: ["NrAmount": "20", "UsmAmount": "200"],
                    adjusted: ["NrAmount": "60", "UsmAmount": "100", "CnrAmount": "25"])))
        #expect(abs(detail.luminanceNoiseReduction - 0.5) < 1e-9)
        #expect(abs(detail.sharpening - -0.5) < 1e-9)
        // Without CnrAmount in DL, falls back to Capture One's 50.
        #expect(abs(detail.colorNoiseReduction - -0.5) < 1e-9)
    }

    // Only the first variant counts.
    @Test func onlyTheFirstVariantCounts() throws {
        let text = """
            <?xml version="1.0"?>
            <IMG><VAR><DL><E K="Exposure" V="0" /></DL><AL><E K="Exposure" V="1" /></AL></VAR>
            <VAR><DL><E K="Exposure" V="0" /></DL><AL><E K="Exposure" V="-2" /></AL></VAR></IMG>
            """
        let edits = try #require(SavedEdits.captureOne(Data(text.utf8)))
        #expect(edits.exposure == 1)
    }

    // What a damaged or crafted file says can't stop the app: a hue far past a turn is brought round, a white balance
    // out of reason isn't one, and two curve points a hair apart are one, the curve equal to itself.
    @Test func whatADamagedFileSaysIsBroughtIntoReason() throws {
        let edits = try #require(
            SavedEdits.adobe(
                crs([
                    "ColorGradeShadowHue": "1e30", "ColorGradeShadowSat": "50", "ColorGradeHighlightHue": "-30",
                    "ColorGradeHighlightSat": "20",
                ])))
        #expect((0..<360).contains(edits.grading.shadows.hue) && edits.grading.highlights.hue == 330)
        var hostile = SavedEdits(app: .lightroom)
        hostile.grading.global = SavedEdits.Tint(hue: 1e300, saturation: 1)
        #expect(hostile.colorTable(dimension: 3).allSatisfy { $0.isFinite })
        #expect(
            SavedEdits.captureOne(
                cos(defaults: ["WhiteBalance": "2;1;1.5"], adjusted: ["WhiteBalance": "2000;1;1.5"]))?.whiteBalance
                == nil)
        let curve = ToneCurve(points: [.init(0, 0.2), .init(1e-318, 0.5), .init(1, 1)])
        #expect(curve.points.count == 2 && curve == curve)
        #expect((0...100).allSatisfy { curve.value(at: Double($0) / 100).isFinite })
        let crafted = try #require(
            SavedEdits.adobe(crs([:], lists: ["ToneCurvePV2012": ["0, 51", "1e-318, 128", "255, 255"]])))
        #expect(crafted == crafted)
    }

    // MARK: The curve and the tables

    // A curve passes through its points, never turns back between them, and is flat past its ends.
    @Test func aCurvePassesThroughItsPointsAndNeverTurnsBack() {
        let curve = ToneCurve(points: [.init(0.1, 0.05), .init(0.3, 0.6), .init(0.5, 0.62), .init(0.9, 0.95)])
        for point in curve.points { #expect(abs(curve.value(at: point.x) - point.y) < 1e-9) }
        let table = (0..<256).map { curve.value(at: Double($0) / 255) }
        #expect(zip(table, table.dropFirst()).allSatisfy { $0 <= $1 + 1e-12 })
        #expect(curve.value(at: 0) == 0.05 && curve.value(at: 1) == 0.95)
        #expect(ToneCurve(points: [.init(0.5, 0.5)]) == .identity)
        #expect(
            ToneCurve.identity.isIdentity && ToneCurve(points: [.init(0, 0), .init(0.5, 0.5), .init(1, 1)]).isIdentity)
        #expect(!curve.isIdentity)
    }

    // Edits that change no tones make straight tables; Contrast spreads them, Blacks lifts the darkest.
    @Test func theToneTablesFollowTheSliders() {
        var edits = SavedEdits(app: .lightroom)
        let straight = edits.toneTables(count: 11)
        #expect(zip(straight.red, (0...10).map { Double($0) / 10 }).allSatisfy { abs($0 - $1) < 1e-9 })
        edits.contrast = 1
        let contrast = edits.toneTables(count: 5)
        #expect(contrast.green[1] < 0.25 && contrast.green[3] > 0.75)
        edits = SavedEdits(app: .lightroom)
        edits.blacks = 1
        #expect(edits.toneTables(count: 5).blue[0] > 0.05)
        edits = SavedEdits(app: .lightroom)
        edits.redCurve = ToneCurve(points: [.init(0, 0.2), .init(1, 1)])
        let tables = edits.toneTables(count: 3)
        #expect(tables.red[0] == 0.2 && tables.green[0] == 0)
    }

    // The color table leaves a gray as it is under a band's shift, takes the saturation out of the band shifted, and
    // makes everything gray in black and white.
    @Test func theColorTableShiftsBandsAndMakesBlackAndWhite() {
        var edits = SavedEdits(app: .lightroom)
        edits.bands[.blue] = SavedEdits.BandShift(saturation: -1)
        let table = edits.colorTable(dimension: 3)
        func entry(_ r: Int, _ g: Int, _ b: Int) -> [Float] {
            let index = ((b * 3 + g) * 3 + r) * 4
            return Array(table[index..<(index + 3)])
        }
        #expect(entry(1, 1, 1) == [0.5, 0.5, 0.5])
        let blue = entry(0, 0, 2)
        #expect(abs(blue[0] - blue[2]) < 0.01)
        let red = entry(2, 0, 0)
        #expect(red[0] > 0.99 && red[1] < 0.01)
        edits = SavedEdits(app: .lightroom)
        edits.grayscale = true
        let gray = edits.colorTable(dimension: 3)
        let green = Array(gray[(1 * 3 * 4)..<(1 * 3 * 4 + 3)])
        #expect(green[0] == green[1] && green[1] == green[2])
        // Capture One's master Color Balance runs in the same Display P3 color table as Shadow/Midtone/Highlight.
        edits = SavedEdits(app: .captureOne)
        edits.balance = SavedEdits.Gains(red: 1, green: 0.7, blue: 0.8)
        #expect(edits.changesColors)
        let balanced = edits.colorTable(dimension: 3)
        let whiteIdx = ((2 * 3 + 2) * 3 + 2) * 4
        #expect(
            abs(balanced[whiteIdx] - 1.0) < 1e-5 && abs(balanced[whiteIdx + 1] - 0.7) < 1e-5
                && abs(balanced[whiteIdx + 2] - 0.8) < 1e-5)
    }
}
