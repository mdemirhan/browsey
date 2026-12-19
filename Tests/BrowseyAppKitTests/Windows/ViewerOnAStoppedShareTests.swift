// Stepping through files on a share that stopped answering holds the Viewer's reads, and nothing else
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Dispatch
import Foundation
import Testing
import os

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ViewerOnAStoppedShareTests {
        private func real(_ harness: ExplorerHarness, _ name: String = "") -> String {
            let path = name.isEmpty ? harness.folder.path : harness.folder.path + "/" + name
            guard let resolved = realpath(path, nil) else { return path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        /// The files of "Share", read by the Viewer: each read held until `answer`, as a share that stopped answering
        /// holds it, then read as ever; with `holding` false, only once `hold` is called.
        private final class StoppedShare: Sendable {
            let folder: DiskPath
            private let gate = DispatchSemaphore(value: 0)
            private let answered = OSAllocatedUnfairLock(initialState: false)
            private let holding: OSAllocatedUnfairLock<Bool>
            private let asked = OSAllocatedUnfairLock(initialState: [DiskPath]())
            private let begun = OSAllocatedUnfairLock(initialState: [DiskPath]())

            init(_ folder: DiskPath, holding: Bool = true) {
                self.folder = folder
                self.holding = OSAllocatedUnfairLock(initialState: holding)
            }

            /// The share stops answering now.
            func hold() { holding.withLock { $0 = true } }

            /// The Viewer asked to read these, in order.
            var askedFor: [DiskPath] { asked.withLock { $0 } }
            /// These were read, or are held reading.
            var readsBegun: [DiskPath] { begun.withLock { $0 } }

            func read(_ path: DiskPath) async -> ViewerFile? {
                guard path.parent == folder else { return await ViewerFile.read(path) }
                asked.withLock { $0.append(path) }
                return await ViewerFile.read(path) { [self] path in
                    begun.withLock { $0.append(path) }
                    if holding.withLock({ $0 }), !answered.withLock({ $0 }) { gate.wait() }
                    return ViewerFile.readNow(path)
                }
            }

            /// The share answers again: every read held goes on, and those after aren't held.
            func answer() {
                let first = answered.withLock { answered in
                    defer { answered = true }
                    return !answered
                }
                guard first else { return }
                for _ in 0..<64 { gate.signal() }
            }
        }

        /// How many wait their turn in the Viewer's lane, as `BlockingWork.counts` tells it: those stepped past too,
        /// until a place comes free.
        private static func waitingForTheViewer() -> Int? {
            guard let match = BlockingWork.counts.firstMatch(of: #/viewer \d+ running, (\d+) waiting/#) else {
                return nil
            }
            return Int(match.1)
        }

        /// Whether nothing runs or waits in the Viewer's lane.
        private static func viewersLaneIsIdle() -> Bool {
            BlockingWork.counts.contains("viewer 0 running, 0 waiting")
        }

        // Arrowing through 40 files of a share that stopped answering holds only the Viewer's few places: a folder's
        // listing, a rename's look at the names taken and a Save in the other pane still run. A file stepped past
        // before its read began is never read, and once the share answers, the Viewer shows the file it is on.
        @Test func steppingThroughAStoppedShareHoldsOnlyTheViewersReads() async throws {
            let harness = try ExplorerHarness.windowless()
            let fileManager = FileManager.default
            let share = harness.folder.appending("Share")
            try fileManager.createDirectory(at: share, withIntermediateDirectories: true)
            let count = 40
            func name(_ index: Int) -> String { String(format: "f%02d.txt", index) }
            for index in 1...count {
                try "file \(index)\n".write(
                    to: share.appendingPathComponent(name(index)), atomically: true, encoding: .utf8)
            }
            let shoot = harness.folder.appending("Shoot")
            try fileManager.createDirectory(at: shoot, withIntermediateDirectories: true)
            for file in ["IMG_0001.JPG", "IMG_0001.xmp", "orphan.xmp"] {
                try "x".write(to: shoot.appendingPathComponent(file), atomically: true, encoding: .utf8)
            }
            try "let a = 1\n".write(to: harness.folder.appending("note.swift"), atomically: true, encoding: .utf8)
            let stopped = StoppedShare(DiskPath(real(harness, "Share")))
            let window = try await WritingWindow.open(in: harness)
            defer {
                stopped.answer()
                Task { await window.close() }
            }
            let tab = window.tab
            tab.updatePreferences { $0.leavesViewerInAnotherFolder = true }
            tab.readViewerFile = { await stopped.read($0) }

            // The other pane edits a file of a disk that answers.
            tab.openFileInOtherPane(DiskPath(real(harness, "note.swift")))
            let other = try #require(tab.otherPane)
            #expect(await waitUntil { other.viewer?.isText == true })
            let editor = try #require(other.viewer)
            editor.setEditing(true)
            editor.textView.insertText("// mine\n", replacementRange: NSRange(location: 0, length: 0))
            #expect(editor.isDirty)

            // This pane steps through the share's files in the Viewer view, a moment on each, as arrowing does.
            let pane = try #require(tab.panes.first { $0 !== other })
            tab.focusPane(pane)
            #expect(await pane.navigate(to: stopped.folder, cause: .command))
            pane.content.select(paths: [stopped.folder.appending(name(1))])
            #expect(tab.viewFile())
            let viewer = try #require(pane.viewer)
            // Each read begun, or waiting its turn, before the next file: those stepped past wait in line until a
            // place comes free. (Another test's read waiting there too lets a step go sooner.)
            let limit = BlockingWork.viewerLimit
            func reached(_ index: Int) -> Bool {
                stopped.readsBegun.count + (Self.waitingForTheViewer() ?? 0) >= index
            }
            try #require(await waitUntil { reached(1) }, "\(BlockingWork.counts)")
            for index in 2...count {
                try #require(tab.stepFile(by: 1))
                try #require(await waitUntil { reached(index) }, "read \(index): \(BlockingWork.counts)")
            }
            // More would hold what the rest of the app reads with, and what follows would wait for good.
            try #require(stopped.readsBegun.count <= limit, "\(BlockingWork.counts)")

            // The other pane saves its edits, goes to another folder and reads it, and renames a picture to a name its
            // sidecar's would take, which is refused.
            editor.save()
            #expect(await waitUntil { !editor.isSaving && !editor.isDirty }, "saved: \(BlockingWork.counts)")
            #expect(try String(contentsOfFile: real(harness, "note.swift"), encoding: .utf8) == "// mine\nlet a = 1\n")
            tab.focusPane(other)
            #expect(await other.navigate(to: DiskPath(real(harness, "Shoot")), cause: .command), "listed")
            #expect(other.content.listedEntry(at: DiskPath(real(harness, "Shoot/orphan.xmp"))) != nil)
            tab.perform(.viewAsPreviewGrid)
            #expect(await waitUntil { other.content.mode == .previewGrid })
            tab.perform(.sidecarsFolded)
            #expect(await waitUntil { !other.content.entries.contains { $0.name == "IMG_0001.xmp" } })
            let renamed = await tab.writeActions?.rename(
                DiskPath(real(harness, "Shoot/IMG_0001.JPG")), to: "orphan.JPG")
            #expect(renamed == .error(message: "An item named \u{201C}orphan.xmp\u{201D} already exists."))
            #expect(stopped.readsBegun.count <= limit && viewer.path == stopped.folder.appending(name(count)))
            #expect(!viewer.isText, "the Viewer's reads still held")

            // The share answers: the Viewer shows the file it is on, the reads held ended, and the ones stepped past
            // before they began never begun.
            stopped.answer()
            let last = stopped.folder.appending(name(count))
            #expect(await waitUntil { viewer.path == last && viewer.textView.string == "file \(count)\n" })
            // Another test's read may take a place for a moment, so which of the first files began isn't known; every
            // one would have, once the share answered, were those stepped past read.
            #expect(stopped.readsBegun.count <= limit + 1, "\(stopped.readsBegun.map(\.name))")
        }

        /// A tab on "Share" of `count` files "f01.txt"…, and "note.txt", whose reads `stopped` holds once told to.
        private func share(_ harness: ExplorerHarness, count: Int) throws -> StoppedShare {
            let share = harness.folder.appending("Share")
            try FileManager.default.createDirectory(at: share, withIntermediateDirectories: true)
            for index in 1...count {
                try "file \(index)\n".write(
                    to: share.appendingPathComponent(String(format: "f%02d.txt", index)), atomically: true,
                    encoding: .utf8)
            }
            try "note\n".write(to: share.appendingPathComponent("note.txt"), atomically: true, encoding: .utf8)
            return StoppedShare(DiskPath(real(harness, "Share")), holding: false)
        }

        /// `pane` steps through the share's first `limit` files in the Viewer view, each read held: every place of the
        /// Viewer's lane.
        private func fill(_ stopped: StoppedShare, from pane: BrowserPane, of tab: MainWindowController) async throws {
            let limit = BlockingWork.viewerLimit
            let begun = stopped.readsBegun.count
            pane.content.select(paths: [stopped.folder.appending("f01.txt")])
            #expect(tab.viewFile())
            try #require(await waitUntil { stopped.readsBegun.count == begun + 1 }, "\(BlockingWork.counts)")
            for index in 2...limit {
                try #require(tab.stepFile(by: 1))
                try #require(await waitUntil { stopped.readsBegun.count == begun + index }, "\(BlockingWork.counts)")
            }
        }

        // Reads let go of while they wait their turn are never begun: the read the Viewer view coming up began,
        // stepped past once it is up or not taken at all as another file was selected before it came up; and a file
        // read again twice is read once.
        @Test func readsLetGoOfWhileTheyWaitAreNeverBegun() async throws {
            let harness = try ExplorerHarness.windowless()
            let limit = BlockingWork.viewerLimit
            let stopped = try share(harness, count: limit + 6)
            defer {
                stopped.answer()
                Task { await harness.close() }
            }
            // The files after those whose reads hold every place.
            func file(_ index: Int) -> DiskPath {
                stopped.folder.appending(String(format: "f%02d.txt", limit + index - 4))
            }
            let note = stopped.folder.appending("note.txt")
            let tab = try await harness.open()
            tab.updatePreferences { $0.leavesViewerInAnotherFolder = true }
            tab.readViewerFile = { await stopped.read($0) }
            tab.openFileInOtherPane(note)
            let other = try #require(tab.otherPane)
            #expect(await waitUntil { other.viewer?.isText == true })
            let editor = try #require(other.viewer)
            // On its own file, not following the list.
            #expect(editor.follows && editor.runBarCommand(.viewerFollow) && !editor.follows)
            let pane = try #require(tab.panes.first { $0 !== other })
            tab.focusPane(pane)
            #expect(await pane.navigate(to: stopped.folder, cause: .command))
            stopped.hold()
            try await fill(stopped, from: pane, of: tab)
            #expect(await tab.closeViewer(in: pane))
            tab.focusPane(pane)

            // The Viewer view comes up as on screen: once its file is read, or a moment has passed.
            tab.holdsViewerOpening = true
            pane.content.select(paths: [file(6)])
            #expect(tab.viewFile())
            #expect(await waitUntil { stopped.askedFor.last == file(6) })
            #expect(await waitUntil { tab.viewerOfView(in: pane)?.path == file(6) }, "up on the file read")
            #expect(tab.stepFile(by: 1))
            #expect(await waitUntil { stopped.askedFor.last == file(7) })
            #expect(await tab.closeViewer(in: pane))
            tab.focusPane(pane)
            pane.content.select(paths: [file(9)])
            #expect(tab.viewFile())
            #expect(await waitUntil { stopped.askedFor.last == file(9) })
            pane.content.select(paths: [file(10)])
            #expect(await waitUntil { tab.viewerOfView(in: pane)?.path == file(10) }, "up on another file")
            #expect(await waitUntil { stopped.askedFor.last == file(10) })

            // The other pane's file, changed on disk, read again twice while every place is held.
            editor.fileChangedOnDisk(modified: nil)
            editor.fileChangedOnDisk(modified: nil)
            #expect(
                await waitUntil { stopped.askedFor.filter { $0 == note }.count == 3 },
                "\(stopped.askedFor.map(\.name)) \(editor.path?.name ?? "-") \(editor.isDirty) \(BlockingWork.counts)")

            stopped.answer()
            let viewer = try #require(tab.viewerOfView(in: pane))
            #expect(await waitUntil { viewer.path == file(10) && viewer.textView.string == "file \(limit + 6)\n" })
            #expect(await waitUntil { Self.viewersLaneIsIdle() }, "\(BlockingWork.counts)")
            let begun = stopped.readsBegun
            let names = begun.map(\.name)
            #expect(!begun.contains(file(6)), "taken as it came up, then stepped past: \(names)")
            #expect(!begun.contains(file(7)), "stepped past, then left: \(names)")
            #expect(!begun.contains(file(9)), "not taken, as it came up on another: \(names)")
            #expect(begun.filter { $0 == note }.count == 2, "read at first, and again once: \(names)")
        }

        // A picture's sidecar changed while its first read waits its turn: the picture takes what the sidecar says
        // now, and the read goes on, the picture shown and watched once it answers, as any is.
        @Test func aSidecarChangedWhileThePicturesFirstReadWaitsLeavesThatRead() async throws {
            let harness = try ExplorerHarness.windowless()
            let stopped = try share(harness, count: BlockingWork.viewerLimit)
            let picture = stopped.folder.appending("p.jpg")
            let folder = harness.folder.appending("Share")
            try TestPictures.writeJPEG(
                width: 60, height: 40, color: .blue, to: folder.appendingPathComponent("p.jpg"))
            func rate(_ stars: Int) throws {
                try Data(
                    """
                    <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
                    <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmp:Rating="\(stars)"/>
                    </rdf:RDF></x:xmpmeta>
                    """.utf8
                ).write(to: folder.appendingPathComponent("p.xmp"))
            }
            try rate(1)
            defer {
                stopped.answer()
                Task { await harness.close() }
            }
            let tab = try await harness.open()
            tab.readViewerFile = { await stopped.read($0) }
            let pane = tab.activePane
            #expect(await pane.navigate(to: stopped.folder, cause: .command))
            stopped.hold()
            try await fill(stopped, from: pane, of: tab)
            let viewer = try #require(pane.viewer)
            pane.content.select(paths: [picture])
            #expect(await waitUntil { stopped.askedFor.last == picture && viewer.path == picture })
            let main = viewer.pictures.main
            #expect(await waitUntil { main.header?.rating == .stars(1) }, "\(String(describing: main.header?.rating))")

            try rate(5)
            viewer.sidecarsChanged([picture])
            #expect(await waitUntil { main.header?.rating == .stars(5) }, "\(String(describing: main.header?.rating))")
            stopped.answer()
            #expect(
                await waitUntil { viewer.watchBegun == picture }, "watched: \(viewer.watchBegun.map(\.name) ?? "none")")
            #expect(main.header?.rating == .stars(5))
        }

        /// What a test holds weakly, to see it let go of.
        private final class Weakly<T: AnyObject> {
            weak var value: T?
            init(_ value: T?) { self.value = value }
        }

        /// A window whose Viewer view steps through the share's files to the one after the Viewer's places are full:
        /// its viewer, held weakly, and the file whose read waits its turn.
        private func viewerWaitingItsTurn(
            _ harness: ExplorerHarness, _ stopped: StoppedShare
        ) async throws -> (Weakly<ViewerController>, DiskPath) {
            let tab = try await harness.open()
            tab.readViewerFile = { await stopped.read($0) }
            let pane = tab.activePane
            #expect(await pane.navigate(to: stopped.folder, cause: .command))
            stopped.hold()
            try await fill(stopped, from: pane, of: tab)
            let waiting = stopped.folder.appending(String(format: "f%02d.txt", BlockingWork.viewerLimit + 1))
            #expect(tab.stepFile(by: 1))
            #expect(await waitUntil { stopped.askedFor.last == waiting })
            return (Weakly(pane.viewer), waiting)
        }

        // A window closed while its Viewer's read waits its turn lets go of the read: it is never begun.
        @Test func aClosedWindowsViewerReadWaitingItsTurnIsNeverBegun() async throws {
            let harness = try ExplorerHarness.windowless()
            let stopped = try share(harness, count: BlockingWork.viewerLimit + 2)
            defer { stopped.answer() }
            let (viewer, waiting) = try await viewerWaitingItsTurn(harness, stopped)
            #expect(viewer.value != nil)

            await harness.close()
            #expect(await waitUntil { viewer.value == nil }, "the window's viewer let go of")
            stopped.answer()
            #expect(await waitUntil { Self.viewersLaneIsIdle() }, "\(BlockingWork.counts)")
            #expect(!stopped.readsBegun.contains(waiting), "\(stopped.readsBegun.map(\.name))")
        }
    }
}
