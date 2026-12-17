// Who hears of a change in a pane's list: one action an owner, kept while the owner is
/// Who hears of a change in a pane's list: one action an owner, so one listening doesn't take the place of another,
/// and an owner that listens again takes the place of its own. An owner gone is heard no more. A listener told may
/// listen again, or tell again, as it is told: those told are the ones listening when `tell` began.
@MainActor
final class PaneListeners {
    private var listeners: [ObjectIdentifier: (owner: Weak<AnyObject>, action: () -> Void)] = [:]

    func set(_ action: @escaping () -> Void, for owner: AnyObject) {
        listeners[ObjectIdentifier(owner)] = (Weak(owner), action)
    }

    /// Each owner still there is told, in no set order.
    func tell() {
        listeners = listeners.filter { $0.value.owner.value != nil }
        let actions = listeners.values.map(\.action)
        for action in actions { action() }
    }
}
