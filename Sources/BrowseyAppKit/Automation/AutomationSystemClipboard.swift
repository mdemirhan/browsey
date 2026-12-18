#if DEBUG
    import AppKit
    import BrowseyFileSystem
    import BrowseyFoundation

    extension AutomationRunner {
        /// The `systemClipboard` step: the run's own system's clipboard used as another app would, or looked at, and
        /// what it and Browsey's clipboard hold now.
        func systemClipboard(_ action: String, paths: [String], text: String?, controller: MainWindowController)
            async -> Outcome
        {
            let clipboard = controller.services.clipboard
            guard let system = clipboard.system else { return Outcome(.failed, "no system's clipboard") }
            let pasteboard = system.pasteboard
            // Another app's copy comes after what Browsey wrote, as a person's would, and what is read is what it wrote.
            await system.settled()
            switch action {
            case "files":
                pasteboard.clearContents()
                let expanded = paths.map { ($0 as NSString).expandingTildeInPath }
                pasteboard.writeObjects(expanded.map { DiskPath($0).fileURL() as NSURL })
            case "text":
                pasteboard.clearContents()
                pasteboard.setString(text ?? "", forType: .string)
            case "clear":
                pasteboard.clearContents()
            case "look":
                if let taken = await clipboard.lookAtSystem() { controller.clipboardUI.clipboardTookIn(taken) }
            default:
                break
            }
            return Outcome(.ok, Self.describe(pasteboard, clipboard))
        }

        /// "system: a.txt, b.txt · Browsey: 2 to copy, 1 to move · only here · put back 3"
        private static func describe(_ pasteboard: NSPasteboard, _ clipboard: SharedClipboard) -> String {
            let addresses = pasteboard.pasteboardItems?.compactMap { $0.string(forType: .fileURL) } ?? []
            let system: String
            if !addresses.isEmpty {
                system = addresses.compactMap { URL(string: $0)?.lastPathComponent }.joined(separator: ", ")
            } else if let text = pasteboard.string(forType: .string) {
                system = "text \u{201C}\(text)\u{201D}"
            } else {
                system = "empty"
            }
            let contents = clipboard.contents
            var parts = ["system: \(system)"]
            let copied = contents.copiedPaths.count
            let cut = contents.cutPaths.count
            parts.append(
                contents.hasItems
                    ? "Browsey: \([copied > 0 ? "\(copied) to copy" : nil, cut > 0 ? "\(cut) to move" : nil].compactMap { $0 }.joined(separator: ", ")) (\(contents.sourcePaths.map { NodePath.basename($0) }.joined(separator: ", ")))"
                    : "Browsey: empty")
            if clipboard.isOnlyHere { parts.append("only here") }
            if let kept = clipboard.previous { parts.append("put back \(kept.picks.count)") }
            return parts.joined(separator: " \u{B7} ")
        }
    }
#endif
