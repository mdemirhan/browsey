// Which part of the window carries out each command, and the write commands while the toolbar is being customized
import AppKit
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct CommandAreaTests {
    // The write commands' area is what `performWriteCommand` takes, but Rename. `performWriteCommand` always takes
    // Rename, and while the toolbar is customized `perform` stops it at its gate, so the selection handler's case for
    // it can't be reached today; it is kept.
    @Test func theWriteCommandsAreaIsWhatTheWriteCoordinatorTakesButRename() {
        let writes = Set(AppCommand.allCases.filter { CommandArea.of($0) == .writes })
        #expect(writes == MainWindowController.writeCommands.subtracting([.renameSelection]))
        #expect(CommandArea.of(.renameSelection) == .selectionAndEdit)
    }

    // Every area has commands of its own.
    @Test func everyAreaHasCommands() {
        let used = Set(AppCommand.allCases.map(CommandArea.of))
        #expect(used == Set(CommandArea.allCases))
    }

    // Each area's handler has a case for every command of its area and for no other, read from the window's source:
    // a command the compiler gives an area but its handler leaves out would only reach the handler's `default`, and
    // running every command for real to find it would open windows, sheets and Settings.
    @Test func eachHandlerHasACaseForEveryCommandOfItsAreaAndNoOther() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(
            "../../../Sources/BrowseyAppKit/Windows/MainWindowController.swift")
        let source = try String(contentsOf: file.standardizedFileURL, encoding: .utf8)
        // The handler of each area, as `performCommand` routes to it.
        let routes = try Regex(#"        case \.(\w+): (perform\w+Command)\(command\)"#)
        var handlers: [String: String] = [:]
        for match in source.matches(of: routes) {
            handlers[String(match.output[2].substring ?? "")] = String(match.output[1].substring ?? "")
        }
        #expect(handlers.count == CommandArea.allCases.count - 1)
        let label = try Regex(#"\.(\w+)"#)
        for (handler, area) in handlers {
            let start = try #require(source.range(of: "    private func \(handler)(_ command: AppCommand) {"))
            let end = try #require(
                source.range(of: "        default: assertionFailure", range: start.upperBound..<source.endIndex))
            // The labels of its cases: a case's patterns run from `case` to the colon that ends them.
            var cased: Set<String> = []
            var inPattern = false
            for line in source[start.upperBound..<end.lowerBound].split(separator: "\n") {
                if line.hasPrefix("        case ") { inPattern = true }
                guard inPattern else { continue }
                let patterns = line.hasPrefix("        case ") ? line.dropFirst("        case ".count) : line[...]
                let upToColon = patterns.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                for match in upToColon[0].matches(of: label) { cased.insert(String(match.output[1].substring ?? "")) }
                if upToColon.count > 1 { inPattern = false }
            }
            let expected = Set(AppCommand.allCases.filter { "\(CommandArea.of($0))" == area }.map(\.rawValue))
            #expect(
                cased == expected,
                "\(handler): missing \(expected.subtracting(cased)), extra \(cased.subtracting(expected))")
        }
    }
}

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct CustomizingToolbarCommandsTests {
        // While the toolbar is being customized the window waits, as under a sheet. ⌘Z waits with the other commands
        // (`ShortcutPolicy.canHandle`), and ⌘C, which a field of the sheet may have, goes up the responder chain: the
        // write coordinator takes neither, and nothing goes on the clipboard. Once the sheet ends, ⌘C copies the file.
        @Test func undoWaitsAndCopyGoesUpTheResponderChainWhileTheToolbarIsCustomized() async throws {
            let window = try await WritingWindow.open(in: try ExplorerHarness.windowless(inWindowServer: true))
            let tab = window.tab
            let nsWindow = try #require(tab.window)
            var sent: [Selector] = []
            tab.sendEditAction = { sent.append($0) }
            // Something to undo.
            window.select(["note.txt"])
            tab.perform(.duplicateSelection)
            #expect(await waitUntil { window.exists("note copy.txt") })
            window.select(["note.txt"])
            tab.perform(.customizeToolbar)
            #expect(await waitUntil { nsWindow.attachedSheet != nil })
            #expect(tab.isCustomizingToolbar)

            tab.perform(.undo)
            #expect(sent.isEmpty)
            tab.perform(.editCopy)
            #expect(sent == [#selector(NSText.copy(_:))])
            #expect(!tab.services.clipboard.contents.hasItems)

            nsWindow.endSheet(try #require(nsWindow.attachedSheet))
            #expect(await waitUntil { nsWindow.attachedSheet == nil && !tab.isCustomizingToolbar })
            tab.perform(.editCopy)
            let copied = tab.services.clipboard.contents.sourcePaths.map { ($0 as NSString).lastPathComponent }
            #expect(copied == ["note.txt"])
            #expect(sent.count == 1)
            #expect(window.exists("note copy.txt"))
            await window.close()
        }
    }
}
