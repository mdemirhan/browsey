import BrowseyFileSystem
import BrowseyFoundation
import Foundation

public enum LaunchContext {
    /// `resolveStartupFolderPath`: the folder named in `argv` (the launch arguments, without the executable's path) by
    /// `--folder <p>`, `--folder=<p>`, or the first positional argument that is not the app's own path; `~` is expanded
    /// and the path must be a directory.
    public static func resolveStartupFolderPath(
        argv: [String], cwd: String, homePath: DiskPath = .home, appPath: String? = nil,
        isDirectory: (String) -> Bool = LaunchContext.isDirectoryOnDisk
    ) -> String? {
        guard
            let rawPath = folderOption(argv)
                ?? positionalFolderArgument(argv, cwd: cwd, homePath: homePath, appPath: appPath)
        else { return nil }
        // A relative path from `/`, where `open` starts every app, was meant from elsewhere (`launchFlagPath`). "~" and
        // "~/…" are home's, as `resolveLaunchPath` reads them; "~name" is a relative name.
        if cwd == "/", rawPath.utf8.first != UInt8(ascii: "/"), rawPath != "~", !rawPath.utf8.starts(with: "~/".utf8) {
            return nil
        }
        let candidate = resolveLaunchPath(rawPath, cwd: cwd, homePath: homePath)
        return isDirectory(candidate) ? candidate : nil
    }

    /// `describeOpenedPath`: what Browsey does with an item macOS asks it to open: a disk image is opened, a folder is
    /// shown, and any other item is shown selected in its folder. Nil for one that isn't there. `isDirectory` answers nil
    /// for that too.
    public static func describeOpenedPath(
        _ path: DiskPath, isDirectory: (DiskPath) -> Bool? = LaunchContext.isDirectoryIfThere
    ) -> OpenRequest? {
        // Before the folder test: a sparse bundle is a folder.
        if DiskImageNames.isDiskImagePath(path) { return OpenRequest(path: path, kind: .diskImage) }
        return isDirectory(path).map { OpenRequest(path: path, kind: $0 ? .folder : .reveal) }
    }

    public static func isDirectoryIfThere(_ path: DiskPath) -> Bool? {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path.string, isDirectory: &isDirectory)
            ? isDirectory.boolValue : nil
    }

    /// A path a launch flag names (`--user-data-dir`, `--automation`, `--out`, `--elements`, `--snapshot`), whole: `~`
    /// expanded, and a relative path taken from the folder the app was started in. Nil for a relative path when that
    /// folder is `/`: `open` starts every app there, so the path was meant from the folder the command was typed in,
    /// which the app can't know, and taken from `/` it names a folder that can't be written.
    public static func launchFlagPath(_ given: String, currentDirectory: String) -> String? {
        let expanded = (given as NSString).expandingTildeInPath
        if expanded.utf8.first == UInt8(ascii: "/") { return NodePath.resolve(expanded) }
        guard !expanded.isEmpty, currentDirectory.utf8.first == UInt8(ascii: "/"), currentDirectory != "/" else {
            return nil
        }
        return NodePath.resolve(NodePath.join(currentDirectory, expanded))
    }

    public static func resolveWorkingDirectory(envPWD: String?, cwd: String) -> String {
        if !cwd.isEmpty, cwd.utf8.first == UInt8(ascii: "/") { return cwd }
        if let envPWD, envPWD.utf8.first == UInt8(ascii: "/") { return envPWD }
        return cwd
    }

    public static func isDirectoryOnDisk(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private static func folderOption(_ argv: [String]) -> String? {
        for (index, value) in argv.enumerated() where !value.isEmpty {
            if value == "--folder" {
                return argv.indices.contains(index + 1) ? argv[index + 1] : nil
            }
            if value.hasPrefix("--folder=") {
                let folder = String(value.dropFirst("--folder=".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                return folder.isEmpty ? nil : folder
            }
        }
        return nil
    }

    private static func positionalFolderArgument(_ argv: [String], cwd: String, homePath: DiskPath, appPath: String?)
        -> String?
    {
        for value in argv {
            if value.isEmpty || value.hasPrefix("-") { continue }
            if let appPath, resolveLaunchPath(value, cwd: cwd, homePath: homePath) == appPath { continue }
            return value
        }
        return nil
    }

    /// The typed path, whole; what follows "~/" is taken from home, as typed.
    private static func resolveLaunchPath(_ rawPath: String, cwd: String, homePath: DiskPath) -> String {
        if rawPath == "~" { return homePath.string }
        if rawPath.utf8.starts(with: "~/".utf8) {
            let rest = String(decoding: rawPath.utf8.dropFirst(2), as: UTF8.self)
            return NodePath.resolve(NodePath.join(homePath.string, rest))
        }
        return rawPath.utf8.first == UInt8(ascii: "/") ? rawPath : NodePath.resolve(NodePath.join(cwd, rawPath))
    }
}
