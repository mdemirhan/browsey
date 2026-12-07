// What the Info panel's view tests share: the views under one with an identifier, a field's text, a view laid out
// at a size
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
func findViews(_ id: String, in root: NSView) -> [NSView] {
    var found: [NSView] = root.accessibilityIdentifier() == id && !root.isHidden ? [root] : []
    for child in root.subviews where !child.isHidden { found += findViews(id, in: child) }
    return found
}

@MainActor
func fieldText(_ view: NSView) -> String {
    (view as? NSTextField)?.stringValue ?? (view as? TextStyleSource)?.styleTextField?.stringValue ?? ""
}

@MainActor
func laidOut<V: NSView>(_ view: V, width: Double, height: Double) -> V {
    view.frame = NSRect(x: 0, y: 0, width: width, height: height)
    view.layoutSubtreeIfNeeded()
    return view
}
