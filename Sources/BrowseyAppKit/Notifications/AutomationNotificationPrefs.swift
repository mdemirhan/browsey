#if DEBUG
    import BrowseyFoundation

    /// `notificationsEnabled` in a scenario's `prefs`: the capture tool's pictures kept free of notifications. It is no
    /// setting (notifications always show), so it is the scenarios' own key, outside `PreferenceKey`.
    @MainActor
    enum AutomationNotificationPrefs {
        static let key = "notificationsEnabled"

        private static var registered = false

        static func registerOnce() {
            guard !registered else { return }
            registered = true
            AutomationPrefs.registerScenarioKey(key) { value, context in
                guard let controller = context.controller else { return .unsupported(key) }
                guard case .bool(let enabled) = value else { return .failed("\(key) \(value)") }
                guard let toasts = controller.notifications?.toasts else { return .unsupported(key) }
                toasts.isEnabled = { enabled }
                if !enabled { toasts.clear() }
                return .applied
            }
        }
    }
#endif
