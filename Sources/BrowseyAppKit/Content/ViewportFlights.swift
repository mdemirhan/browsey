// The reads of the rows on screen under way, of their details or of their tags
import BrowseyFoundation

/// The reads of the rows on screen under way, each a task for some paths read for a generation of its cache: kept
/// while they are still of use, stopped when the rows scroll away, all stopped with the folder. Which cache they fill,
/// and what besides the rows on screen keeps one of use, its owner says.
@MainActor
struct ViewportFlights {
    private struct Flight {
        var id: Int
        var task: Task<Void, Never>
        var paths: [String]
        var keys: Set<DiskPath>
        var generation: Int
    }

    private var flights: [Flight] = []
    private var lastID = 0

    var isEmpty: Bool { flights.isEmpty }

    /// The number the next read is filed under, which its task lands with (`land`).
    mutating func nextID() -> Int {
        lastID += 1
        return lastID
    }

    mutating func add(_ id: Int, task: Task<Void, Never>, paths: [String], keys: Set<DiskPath>, generation: Int) {
        flights.append(Flight(id: id, task: task, paths: paths, keys: keys, generation: generation))
    }

    /// The read `id` came back: true, and it is under way no longer, unless it was stopped meanwhile.
    mutating func land(_ id: Int) -> Bool {
        guard let index = flights.firstIndex(where: { $0.id == id }) else { return false }
        flights.remove(at: index)
        return true
    }

    /// Every read stops; `cancel` tells its cache, with the paths, their keys and the generation they were read for.
    mutating func stopAll(_ cancel: (_ paths: [String], _ keys: Set<DiskPath>, _ generation: Int) -> Void) {
        let stopped = flights
        flights = []
        for flight in stopped {
            flight.task.cancel()
            cancel(flight.paths, flight.keys, flight.generation)
        }
    }

    /// The reads no longer of use stop: those with none of `wanted` (the rows on screen now) for which `stillNeeded`
    /// says no. The others go on, so reads that overlap aren't made twice.
    mutating func stop(
        sharingNoneOf wanted: Set<DiskPath>, unless stillNeeded: (Set<DiskPath>) -> Bool,
        cancel: (_ paths: [String], _ generation: Int) -> Void
    ) {
        var kept: [Flight] = []
        for flight in flights {
            if !flight.keys.isDisjoint(with: wanted) || stillNeeded(flight.keys) {
                kept.append(flight)
            } else {
                flight.task.cancel()
                cancel(flight.paths, flight.generation)
            }
        }
        flights = kept
    }

    /// `paths` by the folder each is in, folders in the order they first come: search results and the Trash span
    /// several, and each is read on its own, so a slow one keeps only its own rows waiting.
    static func byFolder(_ paths: [String]) -> [(folder: DiskPath, paths: [String])] {
        var byFolder: [DiskPath: [String]] = [:]
        var order: [DiskPath] = []
        for path in paths {
            let parent = DiskPath(path).parent
            if byFolder[parent] == nil { order.append(parent) }
            byFolder[parent, default: []].append(path)
        }
        return order.map { ($0, byFolder[$0] ?? []) }
    }
}
