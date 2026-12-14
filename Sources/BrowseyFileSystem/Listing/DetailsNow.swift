// An item's details as they are now, from what was read of them and what the listing says

/// What was read of an item's details (`read`) and whether it changed since (`changed`): each detail is taken as it is
/// now by `value`, the one rule for every reader that shows details where no row on screen reads them again (the status
/// bar's size, the Info panel's facts and total of several items).
public struct DetailsNow: Sendable {
    public let read: EntryMetadata?
    /// What was read is from before a change: to be read again where the listing has nothing.
    public let changed: Bool

    public init(read: EntryMetadata?, changed: Bool) {
        self.read = read
        self.changed = changed
    }

    /// One detail as it is now: what was read since the item last changed, even where it is nothing (a file read as
    /// gone has no size, whatever the listing had); else, read before a change, the listing's (`listed`, read with
    /// the change), or what was read where the listing says nothing; never read, the listing's.
    public func value<Value>(_ field: (EntryMetadata) -> Value?, listed: Value?) -> Value? {
        guard let read else { return listed }
        return changed ? listed ?? field(read) : field(read)
    }
}
