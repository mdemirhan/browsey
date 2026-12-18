#if DEBUG
    import BrowseyFoundation

    @MainActor
    enum AutomationClipboardPrefs {
        private static var registered = false

        static func registerOnce() {
            guard !registered else { return }
            registered = true
            AutomationPrefs.register(.markClipboardItems) { value, context in
                guard let controller = context.controller else { return .unsupported("markClipboardItems") }
                guard case .bool(let enabled) = value else { return .failed("markClipboardItems \(value)") }
                controller.updatePreferences { $0.markClipboardItems = enabled }
                controller.clipboardUI.marksChanged()
                return .applied
            }
        }
    }
#endif
