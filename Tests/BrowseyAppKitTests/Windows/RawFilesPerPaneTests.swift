import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    /// How RAW files show (what they show, Use Saved Edits and Auto-Adjust) is each pane's, as the picture tools are:
    /// a pane that never chose starts with the app's, the last choice made in any pane, and a
    /// choice is that pane's from then on and the app's. A switch turned while a RAW shows renders it again at once,
    /// the picture changing once.
    @MainActor
    @Suite struct RawFilesPerPaneTests {
        private func real(_ harness: ExplorerHarness, _ name: String = "") -> String {
            let path = name.isEmpty ? harness.folder.path : harness.folder.path + "/" + name
            guard let resolved = realpath(path, nil) else { return path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        /// A tab on the harness's folder with two RAWs, the first with Lightroom's edits beside it (two stops
        /// brighter), read.
        private func tabWithRaws(_ harness: ExplorerHarness) async throws -> MainWindowController {
            for name in ["a.dng", "b.dng"] {
                try TestPictures.writeDNG(
                    width: 600, height: 400, raw: TestPictures.Color(0.15, 0.15, 0.15), embedded: .red,
                    embeddedWidth: 300, to: harness.folder.appending(name))
            }
            let packet = """
                <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
                <rdf:Description rdf:about="" xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
                 xmlns:xmpMM="http://ns.adobe.com/xap/1.0/mm/"
                 xmlns:stEvt="http://ns.adobe.com/xap/1.0/sType/ResourceEvent#"
                 crs:HasSettings="True" crs:Exposure2012="+2.00"><xmpMM:History><rdf:Seq>
                 <rdf:li stEvt:action="saved" stEvt:softwareAgent="Adobe Photoshop Lightroom Classic 13.0.1 (Macintosh)"/>
                 </rdf:Seq></xmpMM:History></rdf:Description>
                </rdf:RDF></x:xmpmeta>
                """
            try Data(packet.utf8).write(to: harness.folder.appending("a.xmp"))
            let tab = try await harness.open()
            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(real(harness, "b.dng"))) != nil })
            return tab
        }

        private func arrived(_ pane: BrowserPane) async {
            #expect(await waitUntil { pane.loaded && pane.hasShownFolder && !pane.isNavigating })
            await settle()
        }

        /// `name` shown in place of `pane`'s folder, its RAW rendered.
        private func view(
            _ name: String, in pane: BrowserPane, of tab: MainWindowController, _ harness: ExplorerHarness
        ) async throws -> ViewerController {
            tab.focusPane(pane)
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, name))) != nil })
            pane.content.select(paths: [DiskPath(real(harness, name))])
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.pictures.main.badge?.isRaw == true && !viewer.pictures.main.isRendering })
            return viewer
        }

        private func brightness(_ slot: PictureSlot) -> Double? {
            slot.drawn.flatMap { TestPictures.middleColor(of: $0.image) }.map { ($0.red + $0.green + $0.blue) / 3 }
        }

        /// The Picture menu, brought up to date as it opens.
        private func pictureMenu(_ viewer: ViewerController) -> NSMenu? {
            let menu = (identified("textViewer.pictureMenu", in: viewer.view).first as? NSPopUpButton)?.menu
            if let menu { menu.delegate?.menuNeedsUpdate?(menu) }
            return menu
        }

        // A switch turned on in one pane is that pane's and the app's; the other pane's stay as they were.
        @Test func aSwitchTurnedInOnePaneLeavesTheOtherAlone() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithRaws(harness)
            let left = tab.activePane
            let right = tab.openSecondPane(at: DiskPath(real(harness)))
            await arrived(right)
            let leftViewer = try await view("a.dng", in: left, of: tab, harness)
            let rightViewer = try await view("a.dng", in: right, of: tab, harness)

            #expect(leftViewer.runPictureCommand(.viewerUseSavedEdits))
            #expect(left.viewSizes?.rawFiles.savedEdits == true)
            #expect(tab.preferences.textViewerSettings.rawFiles.savedEdits)
            #expect(right.viewSizes?.rawFiles.savedEdits == false && !rightViewer.settings.rawFiles.savedEdits)
            #expect(await waitUntil { leftViewer.pictures.main.badge == .raw(.edits(.lightroom)) })
            #expect(rightViewer.pictures.main.badge == .raw(.nothing))

            // Auto-Adjust turned on the right: the left's stays off, the app's takes both.
            #expect(rightViewer.runPictureCommand(.viewerAutoAdjust))
            #expect(right.viewSizes?.rawFiles.autoAdjust == true && left.viewSizes?.rawFiles.autoAdjust == false)
            let app = tab.preferences.textViewerSettings.rawFiles
            #expect(app.savedEdits && app.autoAdjust)
            // The right's file has edits but the right doesn't use them: auto-adjusted.
            #expect(await waitUntil { rightViewer.pictures.main.badge?.isRawAuto == true })

            // A viewer opened again in a pane starts with the pane's.
            #expect(await tab.closeViewer(in: left))
            let again = try await view("b.dng", in: left, of: tab, harness)
            #expect(again.settings.rawFiles == left.viewSizes?.rawFiles)
            #expect(again.settings.rawFiles.savedEdits && !again.settings.rawFiles.autoAdjust)
        }

        // Turned while a RAW shows, the RAW is rendered again at once and the picture changes once: the one rendered
        // before stands in, the badge's spinner turning, never its embedded JPEG; turned off, back the same way.
        @Test func aSwitchTurnedWhileARawShowsChangesThePictureOnce() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithRaws(harness)
            let viewer = try await view("a.dng", in: tab.activePane, of: tab, harness)
            let slot = viewer.pictures.main
            let plain = try #require(brightness(slot))
            let before = try #require(slot.drawn?.image)

            #expect(viewer.runPictureCommand(.viewerUseSavedEdits))
            var badges: [PictureBadge?] = []
            var drawn: [CGImage?] = []
            #expect(
                await waitUntil {
                    badges.append(slot.badge)
                    drawn.append(slot.drawn?.image)
                    return slot.badge == .raw(.edits(.lightroom)) && !slot.isRendering
                })
            #expect(badges.allSatisfy { $0?.isRaw == true }, "\(badges)")
            // Only the picture before and the one after were drawn.
            let images = drawn.compactMap { $0 }.reduce(into: [CGImage]()) { if $0.last !== $1 { $0.append($1) } }
            #expect(images.count <= 2 && images.first === before, "\(images.count) pictures drawn")
            #expect((try #require(brightness(slot))) > plain + 0.1)

            // Off again: the plain rendering kept is shown at once.
            #expect(viewer.runPictureCommand(.viewerUseSavedEdits))
            #expect(await waitUntil { slot.badge == .raw(.nothing) && !slot.isRendering })
            #expect(slot.drawn?.image === before)
        }

        /// What `slot` draws until `done`, polled: each picture once, in order, and every badge seen.
        private func watch(_ slot: PictureSlot, until done: @escaping () -> Bool) async -> (
            pictures: [CGImage], badges: [PictureBadge?], done: Bool
        ) {
            var pictures: [CGImage] = []
            var badges: [PictureBadge?] = []
            let done = await waitUntil {
                if let image = slot.drawn?.image, pictures.last !== image { pictures.append(image) }
                badges.append(slot.badge)
                return done()
            }
            return (pictures, badges, done)
        }

        // A second switch turned: the picture drawn a moment ago (with the first switch's look) stands in, never the
        // RAW as macOS renders it.
        @Test func aSecondSwitchKeepsThePictureDrawnStandingIn() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithRaws(harness)
            let viewer = try await view("a.dng", in: tab.activePane, of: tab, harness)
            let slot = viewer.pictures.main
            let plain = try #require(slot.drawn?.image)
            #expect(viewer.runPictureCommand(.viewerUseSavedEdits))
            #expect(await waitUntil { slot.badge == .raw(.edits(.lightroom)) && !slot.isRendering })
            let edited = try #require(slot.drawn?.image)
            // Auto-Adjust too: the edits win, so it renders the same look again, the edited picture standing in.
            #expect(viewer.runPictureCommand(.viewerAutoAdjust))
            let seen = await watch(slot) { !slot.isRendering && slot.drawn?.image !== edited }
            #expect(seen.done && seen.pictures.first === edited && !seen.pictures.contains { $0 === plain })
            #expect(seen.badges.allSatisfy { $0 == .raw(.edits(.lightroom)) }, "\(seen.badges)")
        }

        // Under J the embedded JPEG stays drawn as a switch turns, with no spinner left turning; J back renders the RAW
        // as the switches are now, from the embedded JPEG, never by way of the plain rendering.
        @Test func aSwitchTurnedUnderJLeavesTheJPEGAndJBackShowsTheNewLook() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithRaws(harness)
            let viewer = try await view("a.dng", in: tab.activePane, of: tab, harness)
            let slot = viewer.pictures.main
            let plain = try #require(slot.drawn?.image)
            #expect(viewer.runPictureCommand(.viewerRawPreview))
            #expect(await waitUntil { slot.badge == .embedded })
            let jpeg = try #require(slot.drawn?.image)
            #expect(viewer.runPictureCommand(.viewerUseSavedEdits))
            await tab.settled()
            #expect(slot.drawn?.image === jpeg && !slot.isRendering && slot.badge == .embedded)
            #expect(viewer.runPictureCommand(.viewerRawPreview))
            let seen = await watch(slot) { slot.badge == .raw(.edits(.lightroom)) && !slot.isRendering }
            #expect(seen.done && !seen.pictures.contains { $0 === plain }, "\(seen.badges)")
        }

        // J pressed while the new look is rendered shows the embedded JPEG at once; J back shows the RAW only as
        // rendered now, never the picture that stood in.
        @Test func jDuringTheWaitShowsTheJPEGAndJBackOnlyTheNewLook() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithRaws(harness)
            let viewer = try await view("a.dng", in: tab.activePane, of: tab, harness)
            let slot = viewer.pictures.main
            let plain = try #require(slot.drawn?.image)
            #expect(viewer.runPictureCommand(.viewerUseSavedEdits))
            #expect(slot.isRendering)
            #expect(viewer.runPictureCommand(.viewerRawPreview))
            #expect(slot.badge == .embedded && !slot.isRendering)
            #expect(viewer.runPictureCommand(.viewerRawPreview))
            let seen = await watch(slot) { slot.badge == .raw(.edits(.lightroom)) && !slot.isRendering }
            #expect(seen.done && !seen.pictures.contains { $0 === plain }, "\(seen.badges)")
        }

        // A file kept rendered plain only, stepped to once a switch is on, shows its embedded JPEG, then the RAW
        // rendered as asked: never the plain rendering first.
        @Test func aFileKeptTheOtherWayGoesFromItsJPEGToTheNewLook() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithRaws(harness)
            let viewer = try await view("b.dng", in: tab.activePane, of: tab, harness)
            let slot = viewer.pictures.main
            // a rendered plain, kept; then back to b, and Auto-Adjust on there.
            viewer.pictures.show(DiskPath(real(harness, "a.dng")), modified: nil, fit: .opening, scale: 1)
            #expect(await waitUntil { slot.badge == .raw(.nothing) && !slot.isRendering })
            let plainA = try #require(slot.drawn?.image)
            viewer.pictures.show(DiskPath(real(harness, "b.dng")), modified: nil, fit: .opening, scale: 1)
            #expect(await waitUntil { slot.badge == .raw(.nothing) && !slot.isRendering })
            #expect(viewer.runPictureCommand(.viewerAutoAdjust))
            #expect(await waitUntil { slot.badge?.isRawAuto == true && !slot.isRendering })
            // To a, kept plain only: its JPEG, then auto-adjusted.
            viewer.pictures.show(DiskPath(real(harness, "a.dng")), modified: nil, fit: .opening, scale: 1)
            let seen = await watch(slot) { slot.badge?.isRawAuto == true }
            #expect(seen.done && !seen.pictures.contains { $0 === plainA }, "\(seen.badges)")
            #expect(seen.badges.allSatisfy { $0 != .raw(.nothing) }, "\(seen.badges)")
        }

        // Use Saved Edits sits in the Picture menu's RAW Files, under what RAW files show, and Auto-Adjust under its own
        // heading above, with what it meters, the app's; ticked as they are, and dimmed while only the embedded JPEG
        // shows, their ticks kept, the meter items while Auto-Adjust is off.
        @Test func theSwitchesSitInRawFilesAndDimUnderEmbeddedJPEGOnly() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithRaws(harness)
            let viewer = try await view("b.dng", in: tab.activePane, of: tab, harness)
            #expect(viewer.runPictureCommand(.viewerAutoAdjust))
            let menu = try #require(pictureMenu(viewer))
            // It fits the smallest laptop screen whole, 900 points less the menu bar's 37, with no scrolling
            // (docs/decisions.md): macOS moves a menu that would run off the screen's bottom up until it fits. 783
            // points with the Auto-Adjust group.
            #expect(menu.size.height < 863, "\(menu.size.height)")
            let titles = menu.items.map { String($0.title.prefix { $0 != "\t" }) }
            let autoHeading = try #require(titles.firstIndex(of: "Auto-Adjust"))
            #expect(
                Array(titles[(autoHeading + 1)...].prefix(5)) == [
                    "Auto-Adjust", "Meter Faces", "Meter Whole Frame", "Don’t Adjust Exposure", "",
                ])
            let heading = try #require(titles.firstIndex(of: "RAW Files"))
            #expect(
                Array(titles[(heading + 1)...].prefix(4)) == [
                    "Embedded JPEG, Then RAW", "Embedded JPEG Only", "RAW Only", "Use Saved Edits",
                ])
            let auto = try #require(menu.items.first { $0.title.hasPrefix("Auto-Adjust") && !$0.isSectionHeader })
            #expect(auto.state == .on && auto.isEnabled)
            // Whole Frame at first, ticked; the meter items on while Auto-Adjust is.
            let wholeFrame = try #require(menu.items.first { $0.title.hasPrefix("Meter Whole Frame") })
            #expect(wholeFrame.state == .on && wholeFrame.isEnabled)
            #expect(menu.items.first { $0.title.hasPrefix("Meter Faces") }?.state == .off)
            #expect(menu.items.first { $0.title.hasPrefix("Use Saved Edits") }?.state == .off)
            // The arrow of the bar's Auto-Adjust button has the same, ticked alike, and Auto-Adjust Settings….
            let autoButton = try #require(
                identified("textViewer.item.autoAdjust", in: viewer.view).first as? ViewerSplitButton)
            #expect(!autoButton.isHidden)
            let arrow = try #require(autoButton.choices)
            func arrowItem(_ title: String) -> NSMenuItem? {
                arrow.items.first { $0.title == title || $0.attributedTitle?.string.hasPrefix(title) == true }
            }
            #expect(arrowItem("Auto-Adjust")?.state == .on && arrowItem("Meter Whole Frame")?.state == .on)
            var settingsAsked = false
            viewer.onOpenAutoAdjustSettings = { settingsAsked = true }
            let settingsItem = try #require(arrowItem("Auto-Adjust Settings…"))
            _ = (settingsItem.target as? NSObject)?.perform(settingsItem.action, with: settingsItem)
            #expect(settingsAsked)
            var chosen: AutoExposure?
            viewer.onAutoExposureChosen = { chosen = $0 }
            let faces = try #require(arrowItem("Meter Faces"))
            _ = (faces.target as? NSObject)?.perform(faces.action, with: faces)
            #expect(chosen == .faces)

            var next = viewer.settings
            next.rawFiles.show = .embeddedOnly
            viewer.settings = next
            viewer.onSettingsChange(next)
            #expect(
                !viewer.pictureCommandApplies(.viewerAutoAdjust) && !viewer.pictureCommandApplies(.viewerUseSavedEdits))
            let dimmed = try #require(
                pictureMenu(viewer)?.items.first { $0.title.hasPrefix("Auto-Adjust") && !$0.isSectionHeader })
            #expect(!dimmed.isEnabled && dimmed.state == .on)
            let meter = try #require(pictureMenu(viewer)?.items.first { $0.title.hasPrefix("Meter Whole Frame") })
            #expect(!meter.isEnabled && meter.state == .on)
            #expect(tab.activePane.viewSizes?.rawFiles == RawFilesOptions(show: .embeddedOnly, autoAdjust: true))
        }

        // A pane copied, Duplicate Tab and the saved tab carry the pane's own.
        @Test func copiesAndSavedTabsCarryThem() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithRaws(harness)
            let left = tab.activePane
            let viewer = try await view("b.dng", in: left, of: tab, harness)
            #expect(viewer.runPictureCommand(.viewerUseSavedEdits))
            #expect(await tab.closeViewer(in: left))
            tab.updatePreferences { $0.textViewerSettings.rawFiles = RawFilesOptions() }
            #expect(left.viewSizes?.rawFiles.savedEdits == true)
            tab.focusPane(left)
            let right = tab.openSecondPane()
            await arrived(right)
            #expect(right.viewSizes?.rawFiles.savedEdits == true)
            #expect(tab.openTab.viewSizes?.rawFiles.savedEdits == true)
            #expect(tab.openTab.secondPane?.viewSizes?.rawFiles.savedEdits == true)
        }
    }
}
