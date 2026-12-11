"""Turns the demo project's web app into a Swift app, in the copy scripts/readme-screenshots.sh makes.

The fixture's app is React: .jsx and .js files, whose icons on a Mac are whichever code editor opens them, and for
which Quick Look makes no preview. The pictures show a Swift app instead: SwiftUI views where the components were,
Swift Testing suites where the tests were, a Package.swift where package.json was. Folders keep their names, so the scenes
open the same paths, and every file and folder keeps its date. TripCard.swift,
which the code Viewer's picture shows, gets its real text from tools/capture/readme/files afterwards. Usage: python3 swift-app.py <project>
"""

import os
import shutil
import sys
from pathlib import Path

project = Path(sys.argv[1])
app = project / "app"


def view(name: str) -> str:
    return f"""import SwiftUI

/// {name.replace("Picker", " picker").replace("Field", " field")}, as the trip screens use it.
struct {name}: View {{
    @Environment(TripStore.self) private var store

    var body: some View {{
        VStack(alignment: .leading, spacing: 8) {{
            Text("{name}")
                .font(.headline)
            Text(store.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }}
        .padding()
    }}
}}

#Preview {{
    {name}()
        .environment(TripStore.preview)
}}
"""


def screen(name: str) -> str:
    return f"""import SwiftUI

/// The {name.removesuffix("Screen").lower()} screen.
struct {name}: View {{
    @Environment(TripStore.self) private var store
    @State private var isEditing = false

    var body: some View {{
        NavigationStack {{
            List(store.trips) {{ trip in
                NavigationLink(value: trip.id) {{
                    TripCard(trip: trip)
                }}
            }}
            .navigationTitle("{name.removesuffix("Screen")}")
            .toolbar {{
                Button("Edit") {{ isEditing.toggle() }}
            }}
        }}
    }}
}}
"""


def tests(name: str, subject: str) -> str:
    return f"""import Testing
@testable import Lighthouse

@Suite struct {name} {{
    @Test func showsTheTripsTitle() {{
        let trip = Trip.sample(title: "Cape Point")
        #expect({subject}.title(for: trip) == "Cape Point")
    }}

    @Test func countsTheStops() {{
        let trip = Trip.sample(stops: 4)
        #expect(trip.stops.count == 4)
    }}
}}
"""


def library(name: str, purpose: str) -> str:
    return f"""import Foundation

/// {purpose}
enum {name} {{
    static func describe(_ trip: Trip) -> String {{
        let days = Calendar.current.dateComponents([.day], from: trip.startsOn, to: trip.endsOn).day ?? 0
        return "\\(trip.title), \\(days + 1) days"
    }}
}}
"""


PACKAGE = """// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lighthouse",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "Lighthouse", targets: ["Lighthouse"]),
    ],
    targets: [
        .target(name: "Lighthouse", path: "app/src"),
        .testTarget(name: "LighthouseTests", dependencies: ["Lighthouse"], path: "app/tests"),
    ]
)
"""

APP = """import SwiftUI

@main
struct LighthouseApp: App {
    @State private var store = TripStore()

    var body: some Scene {
        WindowGroup {
            TripsScreen()
                .environment(store)
        }
    }
}
"""

LIBRARIES = {
    "format": ("Format", "Dates, distances and durations, written as people read them."),
    "geo": ("Geo", "Distances between places on the map."),
    "api": ("APIClient", "Fetches trips from the server and sends back what changed."),
    "storage": ("Storage", "Keeps trips on the device between launches."),
}


def replace(old: Path, new: Path, text: str) -> None:
    """Writes `new` in place of `old`, with old's dates, and keeps the folder's date."""
    folder = old.parent
    folder_times = (folder.stat().st_atime, folder.stat().st_mtime)
    times = (old.stat().st_atime, old.stat().st_mtime)
    old.unlink()
    new.write_text(text)
    os.utime(new, times)
    os.utime(folder, folder_times)


def remove(path: Path) -> None:
    folder = path.parent
    folder_times = (folder.stat().st_atime, folder.stat().st_mtime)
    shutil.rmtree(path) if path.is_dir() else path.unlink()
    os.utime(folder, folder_times)


for file in sorted((app / "src" / "components").glob("*.jsx")):
    stem = file.name.removesuffix(".jsx")
    if stem.endswith(".test"):
        subject = stem.removesuffix(".test")
        replace(file, file.with_name(f"{subject}Tests.swift"), tests(f"{subject}Tests", subject))
    else:
        replace(file, file.with_name(f"{stem}.swift"), view(stem))
for file in sorted((app / "src" / "pages").glob("*.jsx")):
    name = file.name.removesuffix(".jsx") + "Screen"
    replace(file, file.with_name(f"{name}.swift"), screen(name))
for file in sorted((app / "src" / "lib").glob("*.js")):
    name, purpose = LIBRARIES[file.stem]
    replace(file, file.with_name(f"{name}.swift"), library(name, purpose))
replace(app / "src" / "main.jsx", app / "src" / "LighthouseApp.swift", APP)
for file in sorted((app / "tests" / "e2e").glob("*.spec.js")):
    name = file.name.removesuffix(".spec.js").capitalize() + "UITests"
    replace(file, file.with_name(f"{name}.swift"), tests(name, "TripCard"))
for gone in [app / "dist", app / "node_modules", project / "tsconfig.json", project / "bun.lock"]:
    if gone.exists():
        remove(gone)
replace(project / "package.json", project / "Package.swift", PACKAGE)
