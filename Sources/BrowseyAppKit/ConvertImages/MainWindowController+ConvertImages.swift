import AppKit
import BrowseyFileSystem
import BrowseyFoundation

extension MainWindowController {
    /// Starts the conversion the sheet settled; tests swap it to see what was asked.
    static var runConvertImages:
        @MainActor (WindowWriteActions, [DiskPath], ImageConversionOptions, DiskPath?) async -> Void = {
            actions, paths, options, destination in
            _ = await actions.convertImages(paths, options: options, destination: destination)
        }

    /// Whether a folder takes the new images (`lookAtConvertDestination`); tests swap it.
    static var checkConvertDestination: @Sendable (String, String) async -> ConvertImagesSheet.DestinationProblem? =
        lookAtConvertDestination

    /// Whether a folder takes the new images: there, writable, and not in the Trash, nor a link into it. Read off the
    /// main thread, as a share or a slow disk may take a while to answer.
    static let lookAtConvertDestination: @Sendable (String, String) async -> ConvertImagesSheet.DestinationProblem? = {
        folder, home in
        if Paths.isInsideTrash(folder, homePath: home) { return .inTrash }
        return await BlockingWork.run(qos: .userInitiated) {
            let resolved = FolderIdentity.realPath(folder)
            let resolvedHome = FolderIdentity.realPath(home)
            if resolved != folder, Paths.isInsideTrash(resolved, homePath: resolvedHome) { return .inTrash }
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
                return .gone
            }
            return FileManager.default.isWritableFile(atPath: folder) ? nil : .notWritable
        }
    }

    /// The formats the sheet offers: those this Mac can write. Tests swap it.
    static var writableImageFormats: @MainActor () -> [ImageFormat] = { ImageFormat.writableHere }

    /// Reads what the sheet needs of the pictures; tests swap it.
    static var readImageInfos: @Sendable ([String]) async -> [ImageInfo?] = { await ImageConverter.infos($0) }

    var convertImagesSheet: ConvertImagesSheetView? {
        dialogs.lazy.compactMap { $0.panel as? ConvertImagesSheetView }.first
    }

    /// Whether the sheet is up: the panes take no keyboard and the list's shortcuts wait.
    var isConvertImagesOpen: Bool { convertImagesSheet != nil }

    /// `openConvertImagesSheet`, every way in: the menus close; a write running is said instead; nothing but images
    /// opens it. The last choices are read as it opens, and the pictures' sizes read meanwhile.
    func openConvertImagesSheet(_ paths: [DiskPath]) {
        AppMenuPresenter.shared.close()
        let actions = writeActions
        if let actions, actions.refuseWhileBusy(.operation(.convertImages)) { return }
        guard !paths.isEmpty, paths.allSatisfy({ ImageConversion.isConvertible(name: $0.name) }),
            let window, convertImagesSheet == nil
        else { return }
        sidebarController.model.clearTypeahead()
        let sheetView = ConvertImagesSheetView(
            sheet: ConvertImagesSheet(
                settings: preferences.convertImagesSettings, count: paths.count,
                formats: Self.writableImageFormats()))
        let scrim = DialogScrim(panel: sheetView, placement: .sheet)
        scrim.setAccessibilityIdentifier("convertImages.scrim")
        sheetView.onCancel = { [weak scrim] in scrim?.dismiss() }
        sheetView.onConvert = { [weak self, weak scrim] settings, remembered, destination in
            scrim?.dismiss()
            self?.updatePreferences { $0.convertImagesSettings = remembered }
            // A folder chosen or remembered is spelled as the disk does before the conversion goes there, as other
            // destinations are: what it made is then selected where that folder is on screen.
            Task { [weak self] in
                var folder: DiskPath?
                // path-border
                if let destination { folder = await BlockingWork.run { DiskPath(destination).asOnDisk() } }
                self?.startConvertImages(paths, options: settings.options, destination: folder)
            }
        }
        // The folder panel opens at the other pane's folder, where one shows, else the first picture's.
        let start = otherPaneFolderForConvert ?? paths.first.map { $0.parent.string }  // path-border
        sheetView.chooseFolder = { [weak window] in await Self.pickDirectory(start, window) }
        let home = trashHomePath
        let check = Self.checkConvertDestination
        sheetView.checkFolder = { folder in await check(folder, home.string) }  // path-border
        scrim.present(in: window)
        sheetView.takeKeyboard()
        let read = Self.readImageInfos
        Task { [weak sheetView] in
            let infos = await read(paths.map(\.string))  // path-border
            sheetView?.read(infos)
        }
    }

    /// A write started meanwhile is said, and the sheet stays closed.
    func startConvertImages(_ paths: [DiskPath], options: ImageConversionOptions, destination: DiskPath? = nil) {
        guard let actions = writeActions else { return }
        if actions.refuseWhileBusy(.operation(.convertImages)) { return }
        let run = Self.runConvertImages
        Task { await run(actions, paths, options, destination) }
    }

    /// The folder the other pane shows, where there are two and it shows one (not search results).
    private var otherPaneFolderForConvert: String? {
        guard showsTwoPanes, let other = panes.first(where: { $0 !== activePane }), other.searchRootPath == nil
        else { return nil }
        return other.shownFolderPath?.string  // path-border
    }
}
