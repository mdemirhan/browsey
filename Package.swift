// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Browsey",
    platforms: [.macOS("26.0")],
    targets: [
        // libarchive is the system's; its headers aren't in the SDK, so they are kept in libarchive/.
        .target(
            name: "CBrowsey", path: "Sources/CBrowsey", cSettings: [.headerSearchPath("libarchive")],
            linkerSettings: [.linkedLibrary("archive"), .linkedLibrary("bz2")]),
        .target(name: "BrowseyFoundation", path: "Sources/BrowseyFoundation"),
        .target(
            name: "BrowseyFileSystem", dependencies: ["BrowseyFoundation", "CBrowsey"],
            path: "Sources/BrowseyFileSystem"),
        .target(
            name: "BrowseyOperations", dependencies: ["BrowseyFoundation", "BrowseyFileSystem", "CBrowsey"],
            path: "Sources/BrowseyOperations"),
        .target(
            name: "BrowseyAppKit",
            dependencies: ["BrowseyFoundation", "BrowseyFileSystem", "BrowseyOperations", "CBrowsey"],
            path: "Sources/BrowseyAppKit"),
        .executableTarget(name: "Browsey", dependencies: ["BrowseyAppKit"], path: "Sources/Browsey"),
        // Golden files, tree snapshots and temp folders for the tests (see CLAUDE.md). A regular target, as all four
        // test bundles share it and a test target can't depend on another test target.
        .target(name: "BrowseyTestSupport", dependencies: ["BrowseyFoundation"], path: "Tests/BrowseyTestSupport"),
        // The app bundle's tests run with the main run loop held from the start (`hold.c`).
        .target(name: "BrowseyTestMainLoop", path: "Tests/BrowseyTestMainLoop"),
        .testTarget(
            name: "BrowseyFoundationTests", dependencies: ["BrowseyFoundation", "BrowseyTestSupport"],
            path: "Tests/BrowseyFoundationTests"),
        .testTarget(
            name: "BrowseyFileSystemTests",
            dependencies: ["BrowseyFileSystem", "BrowseyFoundation", "BrowseyTestSupport"],
            path: "Tests/BrowseyFileSystemTests"),
        .testTarget(
            name: "BrowseyOperationsTests",
            dependencies: ["BrowseyOperations", "BrowseyFoundation", "BrowseyTestSupport"],
            path: "Tests/BrowseyOperationsTests"),
        .testTarget(
            name: "BrowseyAppKitTests",
            dependencies: ["BrowseyAppKit", "BrowseyFoundation", "BrowseyTestSupport", "BrowseyTestMainLoop"],
            path: "Tests/BrowseyAppKitTests"),
    ]
)
