// The viewer's text in Edit: Return, Tab, Shift-Tab, Backspace and a closing bracket edit as the file's language
// says, through the text view, so ⌘Z takes each back and the viewer hears of the edit.
import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct ViewerTextEditingTests {
    private final class Delegate: NSObject, NSTextViewDelegate {
        var changes = 0
        func textDidChange(_ notification: Notification) { changes += 1 }
    }

    /// An editable viewer text in a window, with its own undo, each step grouped by hand as no events run.
    private func editor(_ text: String, language: String, indentation: Indentation? = nil)
        -> (ViewerTextView, UndoManager, Delegate, NSWindow)
    {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
        let view = ViewerTextView(usingTextLayoutManager: false)
        view.frame = scroll.bounds
        view.isRichText = false
        view.allowsUndo = true
        view.isEditable = true
        scroll.documentView = view
        window.contentView = scroll
        view.string = text
        view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        let language = language == "plain" ? TextLanguage.plainText : TextLanguage.with(id: language)!
        view.editRules = TextEditRules(language: language, indentation: indentation)
        let delegate = Delegate()
        view.delegate = delegate
        window.makeFirstResponder(view)
        let undo = view.undoManager!
        undo.groupsByEvent = false
        undo.removeAllActions()
        return (view, undo, delegate, window)
    }

    private func step(_ undo: UndoManager, _ action: () -> Void) {
        undo.beginUndoGrouping()
        action()
        undo.endUndoGrouping()
    }

    @Test func returnCarriesAListOnAndUndoTakesItBack() {
        let (view, undo, delegate, window) = editor("- milk", language: "markdown")
        defer { window.close() }
        step(undo) { view.insertNewline(nil) }
        #expect(view.string == "- milk\n- ")
        #expect(view.selectedRange() == NSRange(location: 9, length: 0))
        #expect(delegate.changes == 1)
        undo.undo()
        #expect(view.string == "- milk")
    }

    @Test func tabShiftsSelectedLinesAndUndoTakesThemBack() {
        let (view, undo, _, window) = editor("a\nb\nc", language: "swift", indentation: .spaces(2))
        defer { window.close() }
        view.setSelectedRange(NSRange(location: 0, length: 3))
        step(undo) { view.insertTab(nil) }
        #expect(view.string == "  a\n  b\nc")
        #expect(view.selectedRange() == NSRange(location: 0, length: 7))
        step(undo) { view.insertBacktab(nil) }
        #expect(view.string == "a\nb\nc")
        undo.undo()
        #expect(view.string == "  a\n  b\nc")
        undo.undo()
        #expect(view.string == "a\nb\nc")
    }

    @Test func aCloserAndBackspaceGoThroughTheView() {
        let (view, undo, _, window) = editor("if x {\n\tfoo()\n\t", language: "swift")
        defer { window.close() }
        step(undo) { view.insertText("}", replacementRange: NSRange(location: NSNotFound, length: 0)) }
        #expect(view.string == "if x {\n\tfoo()\n}")
        undo.undo()
        #expect(view.string == "if x {\n\tfoo()\n\t")

        let (list, listUndo, _, listWindow) = editor("- ", language: "markdown")
        defer { listWindow.close() }
        step(listUndo) { list.deleteBackward(nil) }
        #expect(list.string == "")
    }

    @Test func optionReturnAndOptionTabArePlain() {
        let (view, undo, _, window) = editor("- milk", language: "markdown")
        defer { window.close() }
        step(undo) { view.insertNewlineIgnoringFieldEditor(nil) }
        #expect(view.string == "- milk\n")
        let (code, codeUndo, _, codeWindow) = editor("", language: "swift", indentation: .spaces(4))
        defer { codeWindow.close() }
        step(codeUndo) { code.insertTabIgnoringFieldEditor(nil) }
        #expect(code.string == "\t")
    }

    @Test func undoTakesBackEachKeyAmongTyping() {
        let (view, undo, _, window) = editor("- ", language: "markdown")
        defer { window.close() }
        step(undo) { view.insertText("a", replacementRange: NSRange(location: NSNotFound, length: 0)) }
        step(undo) { view.insertNewline(nil) }
        step(undo) { view.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0)) }
        step(undo) { view.insertNewline(nil) }
        step(undo) { view.insertNewline(nil) }
        #expect(view.string == "- a\n- b\n")
        var seen = [view.string]
        while undo.canUndo {
            undo.undo()
            seen.append(view.string)
        }
        #expect(view.string == "- ")
        // Every state on the way back is one the keys went through.
        let forward = ["- ", "- a", "- a\n- ", "- a\n- b", "- a\n- b\n- ", "- a\n- b\n"]
        #expect(seen.allSatisfy { forward.contains($0) })
    }

    @Test func tabOverEmptyLinesLeavesThem() {
        let (view, undo, _, window) = editor("a\n\n\nb", language: "swift")
        defer { window.close() }
        view.setSelectedRange(NSRange(location: 2, length: 2))
        step(undo) { view.insertTab(nil) }
        #expect(view.string == "a\n\n\nb")
    }

    @Test func withoutRulesOrInReadTheKeysArePlain() {
        let (view, undo, _, window) = editor("- milk", language: "markdown")
        defer { window.close() }
        view.editRules = nil
        step(undo) { view.insertNewline(nil) }
        #expect(view.string == "- milk\n")
    }
}
