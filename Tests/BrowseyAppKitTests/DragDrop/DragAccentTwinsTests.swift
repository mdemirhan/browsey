// A drag over one of two folders whose paths differ only in how an accent is stored.
// It guards that a path is told from another by its bytes (docs/process/paths.md): a new feature that touches a
// path adds its case here, or in a suite like it.
import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    /// "café" with its "é" as one scalar, and as an "e" with the accent after it: two rows on a disk that keeps both.
    @MainActor
    @Suite struct DragAccentTwinsTests {
        // The row under the drag is the one that shows it, when the drag goes from one of the two to the other.
        @Test func theRowUnderTheDragIsTheOneThatShowsIt() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let content = tab.content
            let composed = (tab.shownFolderPath?.string ?? "") + "/caf\u{E9}"
            let decomposed = (tab.shownFolderPath?.string ?? "") + "/cafe\u{301}"

            content.setDropTarget(DiskPath(composed), .valid, background: nil)
            #expect(content.dropState(for: DiskPath(composed)) == .valid)
            #expect(content.dropState(for: DiskPath(decomposed)) == nil)

            content.setDropTarget(DiskPath(decomposed), .valid, background: nil)
            #expect(content.dropState(for: DiskPath(decomposed)) == .valid)
            #expect(content.dropState(for: DiskPath(composed)) == nil)

            content.setDropTarget(nil, nil, background: nil)
            #expect(content.dropState(for: DiskPath(decomposed)) == nil)
            await harness.close()
        }

        // A drop on one of the two folders goes into it, though the other is the item dragged.
        @Test func aDropOnOneTakesTheOtherAsAnItem() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let composed = (tab.shownFolderPath?.string ?? "") + "/caf\u{E9}"
            let decomposed = (tab.shownFolderPath?.string ?? "") + "/cafe\u{301}"
            let session = DragSession(
                sourceSurface: .external, sourceItems: [DragItem(path: DiskPath(composed), kind: .directory)],
                leadPath: DiskPath(composed), leadKind: .directory)
            func refusal(_ path: String) -> DropRefusal? {
                tab.dragDrop.decide(
                    session, target: TabDragDrop.Target(surface: .tree, path: DiskPath(path), supportsMove: true),
                    offersMove: true, modifiers: [.option]
                ).refusal
            }
            #expect(refusal(decomposed) == nil)
            #expect(refusal(composed) == .samePath)
            await harness.close()
        }
    }
}
