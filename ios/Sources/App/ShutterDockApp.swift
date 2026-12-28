import CameraKit
import SwiftUI

/// The name shown inside the app and used for its folder in Photos.
let appName = "ShutterDock"

@main
struct ShutterDockApp: App {
    @State private var library = LibraryModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Cameras", systemImage: "camera") { CamerasScreen() }
                Tab("Library", systemImage: "photo.on.rectangle.angled") { LibraryScreen() }
            }
            .environment(library)
            .tint(.orange)
        }
    }

    /// Debug builds can use the simulated cameras instead of real ones.
    static func session(for brand: Brand) -> any CameraSession {
        #if DEBUG
        if let kind = ProcessInfo.processInfo.environment["SIMULATED_CAMERAS"] {
            return brand.makeSession(.simulated(brand, isV3: kind == "v3"))
        }
        #endif
        return brand.makeSession()
    }
}
