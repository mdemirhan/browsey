// Sort keys for the names of a whole listing, compared faster than name by name
import BrowseyFoundation
import Foundation

/// The names of a listing prepared for sorting in a `NameOrder`. Each name becomes a key whose bytes compare, with
/// `memcmp`, as the order puts the names: ICU's own sort key. Where the system's ICU can't be used, the order compares
/// the names themselves.
struct NameKeys {
    private(set) var bytes: [UInt8] = []
    private(set) var starts: [Int32] = []
    private(set) var hasKey: [Bool] = []
    private(set) var names: [String] = []
    private let order: NameOrder

    var count: Int { names.count }

    init(capacity: Int = 0, order: NameOrder) {
        self.order = order
        bytes.reserveCapacity(capacity * 24)
        starts.reserveCapacity(capacity + 1)
        hasKey.reserveCapacity(capacity)
        names.reserveCapacity(capacity)
    }

    mutating func append(_ name: String) {
        names.append(name)
        starts.append(Int32(bytes.count))
        hasKey.append(order.appendSortKey(of: name, to: &bytes))
    }

    /// The keys as they are read while sorting, with the names whose keys the order couldn't make.
    private struct Buffers {
        let bytes: UnsafeBufferPointer<UInt8>
        let starts: UnsafeBufferPointer<Int32>
        let hasKey: UnsafeBufferPointer<Bool>
        let names: UnsafeBufferPointer<String>
        let order: NameOrder

        /// The names at `left` and `right` as the order puts them, those it holds equal coming out equal.
        func ordered(_ left: Int, _ right: Int) -> Int {
            guard hasKey[left] && hasKey[right] else { return order.compare(names[left], names[right]) }
            let total = bytes.count
            let leftStart = Int(starts[left])
            let rightStart = Int(starts[right])
            let leftEnd = left + 1 < starts.count ? Int(starts[left + 1]) : total
            let rightEnd = right + 1 < starts.count ? Int(starts[right + 1]) : total
            let leftLength = leftEnd - leftStart
            let rightLength = rightEnd - rightStart
            let common = min(leftLength, rightLength)
            if common > 0, let base = bytes.baseAddress {
                let result = memcmp(base + leftStart, base + rightStart, common)
                if result != 0 { return result < 0 ? -1 : 1 }
            }
            return leftLength == rightLength ? 0 : leftLength < rightLength ? -1 : 1
        }
    }

    private func withBuffers<R>(_ body: (Buffers) -> R) -> R {
        bytes.withUnsafeBufferPointer { bytes in
            starts.withUnsafeBufferPointer { starts in
                hasKey.withUnsafeBufferPointer { hasKey in
                    names.withUnsafeBufferPointer { names in
                        body(Buffers(bytes: bytes, starts: starts, hasKey: hasKey, names: names, order: order))
                    }
                }
            }
        }
    }

    /// Compares names as the order puts them, those it holds equal coming out equal; the closure given to `body` takes
    /// the positions of two names and answers negative, zero or positive.
    func withOrderComparator<R>(_ body: (_ compare: (Int, Int) -> Int) -> R) -> R {
        withBuffers { buffers in body { buffers.ordered($0, $1) } }
    }

    /// Compares names for sorting; the closure given to `body` takes the positions of two names and answers
    /// negative, zero or positive. Names the order holds equal are told apart by their text (`NameOrder.compareText`).
    func withComparator<R>(_ body: (_ compare: (Int, Int) -> Int) -> R) -> R {
        withBuffers { buffers in
            body { left, right in
                let compared = buffers.ordered(left, right)
                return compared != 0 ? compared : NameOrder.compareText(buffers.names[left], buffers.names[right])
            }
        }
    }

    /// The positions of the names in order; names of the very same text in the order given.
    func sortedPositions() -> [Int] {
        withComparator { compare in
            var order = Array(0..<count)
            order.sort { left, right in
                let result = compare(left, right)
                return result != 0 ? result < 0 : left < right
            }
            return order
        }
    }
}
