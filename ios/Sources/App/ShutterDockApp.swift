import CameraKit
import SwiftUI

/// The name shown inside the app and used for its folder in Photos.
let appName = "ShutterDock"

@main
struct ShutterDockApp: App {
    @State private var library = LibraryModel()
    @State private var log = PhotoLog()
    @State private var looks = LookStore()
    @State private var edits = EditLog()
    @State private var clipboard = EditClipboard()

    var body: some Scene {
        WindowGroup {
            TabView(selection: $library.tab) {
                Tab("Cameras", systemImage: "camera", value: .cameras) { CamerasScreen() }
                Tab("Library", systemImage: "photo.on.rectangle.angled", value: .library) { LibraryScreen() }
            }
            .environment(library)
            .environment(log)
            .environment(looks)
            .environment(edits)
            .environment(clipboard)
            .tint(.orange)
        }
    }

    /// Debug builds can use the simulated cameras instead of real ones.
    static func session(for brand: Brand) -> any CameraSession {
        #if DEBUG
        if let kind = ProcessInfo.processInfo.environment["SIMULATED_CAMERAS"] {
            return brand.makeSession(.simulated(brand, isV3: kind == "v3", isFlaky: kind == "flaky"))
        }
        #endif
        return brand.makeSession()
    }
}
