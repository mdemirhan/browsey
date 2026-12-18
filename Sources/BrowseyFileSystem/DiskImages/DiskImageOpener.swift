import BrowseyFoundation
import Foundation

public struct HdiutilResult: Sendable, Equatable {
    public var ok: Bool
    public var stdout: String
    public var stderr: String
    /// Stop ended the run before the tool did: what it would have said isn't known.
    public var stopped: Bool

    public init(ok: Bool, stdout: String, stderr: String, stopped: Bool = false) {
        self.ok = ok
        self.stdout = stdout
        self.stderr = stderr
        self.stopped = stopped
    }

    /// The answer of a run Stop ended.
    public static let stopped = HdiutilResult(ok: false, stdout: "", stderr: "", stopped: true)
}

public struct DiskImageOpenResponse: Sendable, Equatable {
    public enum Status: String, Sendable, Equatable {
        /// `stopped`: Stop was pressed while it was being opened; nothing is told, as it was asked for.
        case opened, handedOff, busy, failed, stopped
    }

    public var status: Status
    /// The folder the disk is mounted at, as hdiutil names it.
    public var volumePath: DiskPath?
    public var reason: String?

    public init(status: Status, volumePath: DiskPath? = nil, reason: String? = nil) {
        self.status = status
        self.volumePath = volumePath
        self.reason = reason
    }
}

/// Opening a disk image: Browsey mounts it itself, with hdiutil, so that no Finder window opens on the disk
/// (as one does when macOS's DiskImageMounter mounts it), and the window opens the disk in a tab instead. An
/// image that asks for something first, a password or agreeing to a licence, is handed to DiskImageMounter,
/// which asks in its own windows: hdiutil would ask in a Terminal it doesn't have.
public actor DiskImageOpener {
    /// Runs hdiutil with nothing to read from: a question it asks on the command line (a licence to agree to)
    /// is answered with "no" instead of waiting.
    public typealias RunHdiutil = @Sendable ([String]) async -> HdiutilResult
    /// Opens the image with DiskImageMounter, as Finder would. It is named, not left to macOS's choice of app:
    /// Browsey may be the one chosen for disk images.
    public typealias OpenWithDiskImageMounter = @Sendable (String) async throws -> Void

    /// An image began being opened (nil), or ended so (how).
    public typealias OnOpening = @Sendable (_ imagePath: String, _ ended: DiskImageOpenResponse.Status?) -> Void

    private let runHdiutil: RunHdiutil
    private let openWithDiskImageMounter: OpenWithDiskImageMounter
    private let onMounted: @Sendable () -> Void
    private let onOpening: OnOpening
    private let logError: @Sendable (String) -> Void
    /// Images being mounted now, each with what mounts it, which Stop cancels: opening one again meanwhile (a second
    /// double-click) does nothing, rather than opening its disk twice.
    private var opening: [DiskPath: Task<DiskImageOpenResponse, Never>] = [:]

    /// - Parameter onMounted: a disk was mounted: the list of disks is read again, so it shows at once.
    /// - Parameter onOpening: an image began or ended being opened, for the Activity list, whose Stop is `stop`.
    public init(
        runHdiutil: @escaping RunHdiutil = HdiutilProcess.run,
        openWithDiskImageMounter: @escaping OpenWithDiskImageMounter = HdiutilProcess.openWithDiskImageMounter,
        onMounted: @escaping @Sendable () -> Void,
        onOpening: @escaping OnOpening = { _, _ in },
        logError: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.runHdiutil = runHdiutil
        self.openWithDiskImageMounter = openWithDiskImageMounter
        self.onMounted = onMounted
        self.onOpening = onOpening
        self.logError = logError
    }

    public func open(_ imagePath: String) async -> DiskImageOpenResponse {
        let image = DiskPath(imagePath)
        guard opening[image] == nil else {
            return DiskImageOpenResponse(status: .busy)
        }
        let mounting = Task { await mount(imagePath) }
        opening[image] = mounting
        onOpening(imagePath, nil)
        let response = await mounting.value
        opening[image] = nil
        onOpening(imagePath, response.status)
        return response
    }

    /// Stop for an image being opened: what hdiutil runs for it is told to stop, nothing more is run for it, and it
    /// can be opened again at once. An image not being opened is left alone.
    public func stop(_ imagePath: String) {
        opening[DiskPath(imagePath)]?.cancel()
    }

    private func handOff(_ imagePath: String) async -> DiskImageOpenResponse {
        if Task.isCancelled { return DiskImageOpenResponse(status: .stopped) }
        do {
            try await openWithDiskImageMounter(imagePath)
            return DiskImageOpenResponse(status: .handedOff)
        } catch {
            logError("opening a disk image with DiskImageMounter failed: \(imagePath): \(error)")
            return DiskImageOpenResponse(status: .failed)
        }
    }

    /// What hdiutil says, unless Stop was pressed (nil): then nothing more is run, and a run that failed meanwhile
    /// ("attach canceled") is not taken for a question it would have asked. One that got to its end before Stop
    /// stands.
    private func unlessStopped(_ arguments: [String]) async -> HdiutilResult? {
        guard !Task.isCancelled else { return nil }
        let result = await runHdiutil(arguments)
        return result.stopped || (Task.isCancelled && !result.ok) ? nil : result
    }

    private func mount(_ imagePath: String) async -> DiskImageOpenResponse {
        let stopped = DiskImageOpenResponse(status: .stopped)
        // A password is asked for before hdiutil reads anything else of the image, in a window of its own that
        // Browsey can't tell apart from a stuck mount: it is checked first, and only this check never asks.
        guard let encrypted = await unlessStopped(["isencrypted", "-plist", imagePath]) else { return stopped }
        if encrypted.ok, HdiutilOutput.boolean(in: encrypted.stdout, key: "encrypted") == true {
            return await handOff(imagePath)
        }
        guard let info = await unlessStopped(["imageinfo", "-plist", imagePath]) else { return stopped }
        if info.ok, HdiutilOutput.boolean(in: info.stdout, key: "Software License Agreement") == true {
            return await handOff(imagePath)
        }
        // An image already mounted is attached again in a moment, which tells where its disk is. Stopped, hdiutil is
        // told to stop as Control-C tells it, and takes back what it began; one that gets to its end all the same
        // after Stop leaves the disk mounted, listed in the sidebar (the disks' watcher sees it), with no window on it.
        guard let attached = await unlessStopped(["attach", "-plist", "-noautoopen", imagePath]) else {
            return stopped
        }
        guard attached.ok else {
            let failure = HdiutilOutput.attachFailure(stderr: attached.stderr)
            // Something it would have asked, which the checks above didn't foresee.
            if failure.canceled {
                return await handOff(imagePath)
            }
            logError("mounting a disk image failed: \(imagePath): \(attached.stderr)")
            return DiskImageOpenResponse(status: .failed, reason: failure.reason)
        }
        onMounted()
        // An image with several volumes opens the first by name, as the sidebar lists them; the others are
        // there under Locations.
        let mountPoints = HdiutilOutput.strings(in: attached.stdout, key: "mount-point")
        guard let volumePath = Self.firstByName(mountPoints) else {
            return DiskImageOpenResponse(status: .failed, reason: "no mountable file systems")
        }
        return DiskImageOpenResponse(status: .opened, volumePath: DiskPath(volumePath))
    }

    static func firstByName(_ paths: [String]) -> String? {
        naturallySorted(paths) { path in
            path.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? ""
        }.first
    }
}
