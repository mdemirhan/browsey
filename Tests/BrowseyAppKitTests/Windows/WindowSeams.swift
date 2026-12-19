import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyOperations
import BrowseyTestSupport
import Testing

@testable import BrowseyAppKit

/// The state shared across windows that a test may replace (the window's seams: the visited folders' store, the
/// dialogs' timers, the folder picker and the runners of batch rename and image conversion; drag and drop's, Previews'
/// and the pointer's timings and stand-ins; the app's menu), as it was before each test, put back after it whether it
/// passed or threw. Every test of ExplorerWindowlessTests has it, which runs one test at a time, so no two overlap.
@MainActor
enum WindowSeams {
    /// What one seam was as a test began: putting it back.
    private typealias PutBack = @MainActor () -> Void

    /// A seam read now, and how to put that value back.
    private static func seam<Value>(
        _ read: @escaping @MainActor () -> Value, _ write: @escaping @MainActor (Value) -> Void
    ) -> @MainActor () -> PutBack {
        {
            let value = read()
            return { write(value) }
        }
    }

    private static let seams: [@MainActor () -> PutBack] = [
        seam({ MainWindowController.visitStore }, { MainWindowController.visitStore = $0 }),
        seam({ MainWindowController.dialogTimers }, { MainWindowController.dialogTimers = $0 }),
        seam({ MainWindowController.pickDirectory }, { MainWindowController.pickDirectory = $0 }),
        seam({ MainWindowController.runBatchRename }, { MainWindowController.runBatchRename = $0 }),
        seam({ MainWindowController.runConvertImages }, { MainWindowController.runConvertImages = $0 }),
        seam({ MainWindowController.checkConvertDestination }, { MainWindowController.checkConvertDestination = $0 }),
        seam({ MainWindowController.readImageInfos }, { MainWindowController.readImageInfos = $0 }),
        seam({ MainWindowController.templatesFolderPath }, { MainWindowController.templatesFolderPath = $0 }),
        seam({ MainWindowController.templatesFolderOpened }, { MainWindowController.templatesFolderOpened = $0 }),
        seam({ MainWindowController.showCommandPalette }, { MainWindowController.showCommandPalette = $0 }),
        seam({ MainWindowController.batchRenameInspector }, { MainWindowController.batchRenameInspector = $0 }),
        seam({ MainWindowController.writableImageFormats }, { MainWindowController.writableImageFormats = $0 }),
        seam({ MainWindowController.folderSizesForTests }, { MainWindowController.folderSizesForTests = $0 }),
        seam({ MainWindowController.heldKeyTookApart }, { MainWindowController.heldKeyTookApart = $0 }),
        seam({ TabDragDrop.ownDrag }, { TabDragDrop.ownDrag = $0 }),
        seam({ TabDragDrop.externalDropOperations }, { TabDragDrop.externalDropOperations = $0 }),
        seam({ TabDragDrop.externalDropAnalyses }, { TabDragDrop.externalDropAnalyses = $0 }),
        seam({ TabDragDrop.readDiskIds }, { TabDragDrop.readDiskIds = $0 }),
        seam({ TabDragDrop.bringForward }, { TabDragDrop.bringForward = $0 }),
        seam({ TabDragDrop.modifiers }, { TabDragDrop.modifiers = $0 }),
        seam({ TabDragDrop.dragIsHeldOver }, { TabDragDrop.dragIsHeldOver = $0 }),
        seam({ TabDragDrop.dragWasLetGoOver }, { TabDragDrop.dragWasLetGoOver = $0 }),
        seam({ TabDragDrop.diskAnswerWaitMs }, { TabDragDrop.diskAnswerWaitMs = $0 }),
        seam({ TabDragDrop.lookUpOriginal }, { TabDragDrop.lookUpOriginal = $0 }),
        seam({ PreviewsViewController.lateAfter }, { PreviewsViewController.lateAfter = $0 }),
        seam({ PreviewsViewController.farShapesWait }, { PreviewsViewController.farShapesWait = $0 }),
        seam({ PreviewsViewController.scrollRest }, { PreviewsViewController.scrollRest = $0 }),
        seam({ PreviewsViewController.nearShapesEvery }, { PreviewsViewController.nearShapesEvery = $0 }),
        seam({ PreviewsViewController.readFactsForTests }, { PreviewsViewController.readFactsForTests = $0 }),
        seam({ PreviewsViewController.factsFirstDelay }, { PreviewsViewController.factsFirstDelay = $0 }),
        seam({ PreviewsViewController.iconWait }, { PreviewsViewController.iconWait = $0 }),
        seam({ PreviewsViewController.screenForTests }, { PreviewsViewController.screenForTests = $0 }),
        seam({ PreviewsViewController.screenSpaceForTests }, { PreviewsViewController.screenSpaceForTests = $0 }),
        seam({ PreviewsViewController.sizeRest }, { PreviewsViewController.sizeRest = $0 }),
        seam({ PreviewsViewController.pagesAheadItems }, { PreviewsViewController.pagesAheadItems = $0 }),
        seam({ PreviewItem.fadeAfter }, { PreviewItem.fadeAfter = $0 }),
        seam({ IconViewController.iconScreenSpaceForTests }, { IconViewController.iconScreenSpaceForTests = $0 }),
        seam({ PointerTracker.source }, { PointerTracker.source = $0 }),
        seam({ PointerTracker.buttonIsDown }, { PointerTracker.buttonIsDown = $0 }),
        seam({ PreviewPictureView.reducesMotion }, { PreviewPictureView.reducesMotion = $0 }),
        seam({ InfoSectionFolds.channel }, { InfoSectionFolds.channel = $0 }),
        seam({ FirstClickGate.system }, { FirstClickGate.system = $0 }),
        seam({ ClipboardClashQuestion.ask }, { ClipboardClashQuestion.ask = $0 }),
        seam({ BrowserPane.savedHome }, { BrowserPane.savedHome = $0 }),
        seam({ KeyboardFocus.windows }, { KeyboardFocus.windows = $0 }),
        seam({ PreparingSheet.isEnabled }, { PreparingSheet.isEnabled = $0 }),
        seam({ InfoController.volumeSizes }, { InfoController.volumeSizes = $0 }),
        // Set only when changed: setting it tells every sidebar.
        seam(
            { SidebarVolumes.shared.override },
            { if SidebarVolumes.shared.override != $0 { SidebarVolumes.shared.override = $0 } }),
        seam({ ColorPanelRelay.shared.picked }, { ColorPanelRelay.shared.picked = $0 }),
        // No app yet as the first test of a process begins: nothing to save, and its menu is put back as none.
        seam({ NSApp?.mainMenu }, { NSApp?.mainMenu = $0 }),
    ]

    /// The seams a debug build has alone.
    #if DEBUG
        private static let debugSeams: [@MainActor () -> PutBack] = [
            seam({ BrowserPane.markChangeApplied }, { BrowserPane.markChangeApplied = $0 })
        ]
    #else
        private static let debugSeams: [@MainActor () -> PutBack] = []
    #endif

    private static var saved: [Int: [PutBack]] = [:]
    private static var next = 0

    static func save() -> Int {
        next += 1
        saved[next] = (seams + debugSeams).map { $0() }
        return next
    }

    static func restore(_ id: Int) {
        guard let putBack = saved.removeValue(forKey: id) else { return }
        for seam in putBack { seam() }
    }
}

struct WindowSeamsTrait: TestTrait, SuiteTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? {
        test.isSuite || testCase == nil ? nil : self
    }

    func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        let id = await WindowSeams.save()
        do {
            try await function()
        } catch {
            await WindowSeams.restore(id)
            throw error
        }
        await WindowSeams.restore(id)
    }
}

extension Trait where Self == WindowSeamsTrait {
    /// For a test that replaces one of the window's static seams: they are as they were once it ends, also when it
    /// throws before putting them back.
    static var restoresWindowSeams: Self { WindowSeamsTrait() }
}

extension ExplorerWindowlessTests {
    // Among the windowless tests, so none of them runs while these change the seams and put them back.
    @MainActor
    struct WindowSeamsTests {
        struct Thrown: Error {}

        // A test that replaced a seam and threw before putting it back leaves it as it was.
        @Test func aTestThatThrowsLeavesTheSeamsAsTheyWere() async throws {
            let before = MainWindowController.dialogTimers
            let test = try #require(Test.current)
            await #expect(throws: Thrown.self) {
                try await WindowSeamsTrait().provideScope(for: test, testCase: Test.Case.current) {
                    await MainActor.run { MainWindowController.dialogTimers = TestTimers() }
                    throw Thrown()
                }
            }
            #expect(type(of: MainWindowController.dialogTimers) == type(of: before))
            #expect(!(MainWindowController.dialogTimers is TestTimers))
        }

        // Seams of each kind are put back: a value, a stand-in, an option a harness turns off, the app's menu.
        @Test func everyKindOfSeamIsPutBack() async throws {
            _ = NSApplication.shared
            let wait = TabDragDrop.diskAnswerWaitMs
            let enabled = PreparingSheet.isEnabled
            let menu = NSApp.mainMenu
            let reads = PreviewsViewController.readFactsForTests == nil
            let test = try #require(Test.current)
            try await WindowSeamsTrait().provideScope(for: test, testCase: Test.Case.current) {
                await MainActor.run {
                    TabDragDrop.diskAnswerWaitMs = wait + 1
                    PreparingSheet.isEnabled = !enabled
                    NSApp.mainMenu = NSMenu(title: "test")
                    PreviewsViewController.readFactsForTests = { _ in .unanswered }
                }
            }
            #expect(TabDragDrop.diskAnswerWaitMs == wait)
            #expect(PreparingSheet.isEnabled == enabled)
            #expect(NSApp.mainMenu === menu)
            #expect((PreviewsViewController.readFactsForTests == nil) == reads)
        }
    }
}
