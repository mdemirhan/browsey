import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// How encoding one picture went, off the main thread: its new bytes, or why it has none.
private enum EncodedImage: Sendable {
    case encoded(Data)
    case failed(String)
}

/// How placing one picture's new bytes went, on the disk.
private enum PlacedImage: Sendable {
    case made(String)
    case failed(String)
}

extension WriteCoordinator {
    /// What makes a picture's new bytes: ImageIO's, unless a test gives its own.
    public typealias ImageEncoder = @Sendable (String, ImageConversionOptions) throws -> Data

    /// Makes a converted copy of each picture beside it, or in `destination` where one is given, under its name with
    /// the new format's extension, numbered when that is taken; nothing is replaced and the originals are left as they
    /// are. One picture that can't be converted doesn't keep the others from it; only stopping stops the rest. One
    /// Undo moves the new files to the Trash.
    @discardableResult
    public func convertImages(
        paths requested: [String], options: ImageConversionOptions, destination requestedDestination: String? = nil,
        window: any WriteOperationWindow,
        encode: @escaping ImageEncoder = { path, options in try ImageConverter.convert(path, options) }
    ) async throws -> WriteOperationHandle {
        let paths = requested.map(NodePath.resolve)
        guard !paths.isEmpty else { throw WriteCoordinatorError("There are no images to convert.") }
        let destination = requestedDestination.map(NodePath.resolve)
        var folders: [String] = []
        for folder in destination.map({ [$0] }) ?? paths.map(NodePath.dirname) where !folders.contains(folder) {
            try WriteGuards.assertNotIntoTrash(folder, verb: "made in", homePath: homePath)
            folders.append(folder)
        }
        // A folder chosen that takes no new file is said before anything starts, not once for each picture.
        if let destination {
            let fileSystem = self.fileSystem
            do {
                try await LocalOperations.onDisk { try fileSystem.canModifyFolder(destination) }
            } catch {
                throw WriteCoordinatorError(
                    LocalOperations.describeWriteError(error, missing: NodePath.basename(destination)))
            }
        }
        // The folder the new files are selected in once they are made, when they are all in one.
        let targetPath = folders.count == 1 ? folders[0] : nil
        return try await prepareWithReservedSlot {
        } then: { _, reservation in
            let fileSystem = self.fileSystem
            // As for a copy: undoing it would mean deleting them, on a disk without a Trash.
            let undoable: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return folders.allSatisfy { self.canBeTrashed(in: $0) }
            }
            return try queueLocalWriteOperation(action: .convertImages, window: window, reservation: reservation) {
                local in
                await Self.executeConvertImages(
                    paths, options, destination: destination, targetPath: targetPath, local, fileSystem,
                    encode: encode, undoable: undoable)
            }
        }
    }

    /// How many pictures are encoded at once (the owner, 2026-12-07): four, and two for AVIF, whose encoder already
    /// works on several threads, so more of it at once only adds to the memory. Measured on 45 MP photos: four at once
    /// took a quarter of one's time for JPEG and HEIC, at a few hundred MB more; AVIF at its size gained a fifth.
    nonisolated static func picturesAtOnce(_ format: ImageFormat) -> Int { format == .avif ? 2 : 4 }

    /// Whether the picture at `path` is a camera's RAW, which is converted with no other RAW beside it (the owner,
    /// 2026-12-07): macOS's RAW decoder crashed the app with several RAWs read at once, and a RAW's rendering takes
    /// near a gigabyte while it runs. Pictures of other kinds go on beside it.
    nonisolated static func isRaw(_ path: String) -> Bool {
        PicturePreviewRenderer.isRaw(extension: String(NodePath.extname(path).dropFirst()))
    }

    static func executeConvertImages(
        _ paths: [String], _ options: ImageConversionOptions, destination: String? = nil, targetPath: String?,
        _ operation: LocalWriteOperation,
        _ fileSystem: any LocalWriteFileSystem, encode: @escaping ImageEncoder, undoable: @MainActor () -> Bool
    ) async {
        let startedAt = Date()
        let signal = operation.signal
        let width = picturesAtOnce(options.format)
        // What came of each picture, in the selection's order: each is placed (and numbered) once those before it are,
        // as one at a time would, whichever finishes encoding first.
        var items: [WriteOperationItem] = []
        var completedItemCount = 0
        var cancelled = false
        // One unit per new file, so one that changed since doesn't keep the others from the Trash.
        var units: [UndoUnit] = []
        // How many pictures were begun, and those encoded that wait for their turn to be placed, by their place.
        var begun = 0
        var waiting: [Int: EncodedImage] = [:]
        // A RAW being encoded: the next RAW waits for it, and what comes after that RAW with it, as pictures are begun in
        // the selection's order.
        var rawBeingEncoded = false
        await withTaskGroup(of: (Int, EncodedImage).self) { group in
            // Begins the next pictures, never more than `width` past the first not yet placed, so no more encoded
            // files wait in memory than are encoded at once, and never a RAW while another is encoded; none once Stop
            // is pressed.
            @MainActor func beginMore() {
                while begun < paths.count, begun < items.count + width {
                    if signal.isStopped {
                        cancelled = true
                        return
                    }
                    let index = begun
                    let path = paths[index]
                    if isRaw(path) {
                        if rawBeingEncoded { return }
                        rawBeingEncoded = true
                    }
                    begun += 1
                    operation.emit(
                        operation.progress(
                            .running, completedItemCount: completedItemCount, totalItemCount: paths.count,
                            currentSourcePath: path))
                    let folder = destination ?? NodePath.dirname(path)
                    // On a queue of its own, never on Swift's cooperative threads: ImageIO's AV1 encoder (AVIF) does
                    // its work on those, so holding one while it waits could leave it none.
                    group.addTask {
                        (
                            index,
                            await LocalOperations.onDisk { encodeOne(path, into: folder, options, fileSystem, encode) }
                        )
                    }
                }
            }
            beginMore()
            while let (index, encoded) = await group.next() {
                if isRaw(paths[index]) { rawBeingEncoded = false }
                waiting[index] = encoded
                while let next = waiting.removeValue(forKey: items.count) {
                    let path = paths[items.count]
                    switch next {
                    case .failed(let message):
                        items.append(
                            WriteOperationItem(sourcePath: path, destinationPath: nil, status: .failed, error: message))
                    case .encoded(let data):
                        // Encoding can't be ended part way, so a Stop pressed meanwhile is seen as it ends: nothing is
                        // written once Stop is pressed, and the picture is told as not reached.
                        if signal.isStopped {
                            cancelled = true
                            items += LocalWriteResults.notStartedItems([path])
                            continue
                        }
                        let folder = destination ?? NodePath.dirname(path)
                        let placed = await LocalOperations.onDisk {
                            placeOne(data, from: path, into: folder, options, fileSystem)
                        }
                        switch placed {
                        case .failed(let message):
                            items.append(
                                WriteOperationItem(
                                    sourcePath: path, destinationPath: nil, status: .failed, error: message))
                        case .made(let destinationPath):
                            let created = await LocalOperations.onDisk { () -> UndoStep in
                                .created(
                                    path: destinationPath,
                                    id: readItemId({ try fileSystem.lstat($0) }, destinationPath),
                                    stamp: readItemStamp(StampReader(fileSystem), destinationPath))
                            }
                            units.append(UndoUnit(steps: [created]))
                            completedItemCount += 1
                            items.append(
                                WriteOperationItem(
                                    sourcePath: path, destinationPath: destinationPath, status: .completed))
                            operation.emit(
                                operation.progress(
                                    .running, completedItemCount: completedItemCount, totalItemCount: paths.count,
                                    currentSourcePath: path))
                        }
                    }
                }
                beginMore()
            }
        }
        // The pictures not begun once Stop was pressed.
        if begun < paths.count {
            cancelled = true
            items += LocalWriteResults.notStartedItems(Array(paths[begun...]))
        }
        let failedItemCount = items.filter { $0.status == .failed }.count
        let status = LocalWriteResults.terminalStatus(
            cancelled: cancelled, completedItemCount: completedItemCount, failedItemCount: failedItemCount)
        let error: String? =
            cancelled
            ? LocalWriteResults.stoppedMessage(completedItemCount, ConvertImagesText.stoppedDone)
            : failedItemCount > 0 ? items.first { $0.status == .failed }?.error : nil
        let result = LocalWriteResults.result(
            operationId: operation.operationId, action: .convertImages, targetPath: targetPath, startedAt: startedAt,
            finishedAt: Date(), totalItemCount: paths.count, completedItemCount: completedItemCount, items: items,
            status: status, error: error)
        let undoLog: UndoLog? =
            units.isEmpty ? nil : undoable() ? .undoable(units: units) : .notUndoable(reason: .noTrash)
        operation.emit(
            operation.progress(
                status, completedItemCount: completedItemCount, totalItemCount: paths.count, result: result),
            undoLog: undoLog)
    }

    /// One picture encoded for `folder`. A folder that takes no new file says so before the picture is encoded,
    /// which can take long for a large one.
    private nonisolated static func encodeOne(
        _ path: String, into folder: String, _ options: ImageConversionOptions, _ fileSystem: any LocalWriteFileSystem,
        _ encode: ImageEncoder
    ) -> EncodedImage {
        do {
            try fileSystem.canModifyFolder(folder)
        } catch {
            return .failed(LocalOperations.describeWriteError(error, missing: NodePath.basename(folder)))
        }
        do {
            return .encoded(try encode(path, options))
        } catch let failure as ImageConverter.Failure {
            return .failed(message(failure, options.format))
        } catch {
            return .failed(LocalOperations.describeWriteError(error, missing: NodePath.basename(path)))
        }
    }

    /// One picture's new bytes put into `folder`, on the disk: filled under a hidden name, then given the first free
    /// one of its own.
    private nonisolated static func placeOne(
        _ data: Data, from path: String, into folder: String, _ options: ImageConversionOptions,
        _ fileSystem: any LocalWriteFileSystem
    ) -> PlacedImage {
        let name = ImageConversion.newName(for: NodePath.basename(path), format: options.format)
        let partial = partialFilePath(for: NodePath.join(folder, name))
        do {
            try fileSystem.writeNewFile(partial, data)
        } catch {
            return .failed(LocalOperations.describeWriteError(error, missing: NodePath.basename(folder)))
        }
        do {
            // The first free name; when something takes it between the look and the rename, the next one. The
            // picture's own name is numbered whole: "Scan 3.png" gives "Scan 3 2.png", never "Scan 4.png".
            return .made(
                try place(partial, in: folder, named: name, isFolder: false, numbering: .wholeName, fileSystem))
        } catch {
            try? fileSystem.rm(partial, recursive: false, force: true)
            return .failed(
                LocalOperations.describeWriteError(
                    error, missing: NodePath.basename(folder), existing: name))
        }
    }

    private nonisolated static func message(_ failure: ImageConverter.Failure, _ format: ImageFormat) -> String {
        switch failure {
        case .unreadable(let reason): reason
        case .notAnImage: ConvertImagesText.notAnImage
        case .tooSmall(let size): ConvertImagesText.tooSmall(size)
        case .notWritten: ConvertImagesText.notWritten(format)
        }
    }
}
