import CameraKit
import SwiftUI

/// The name shown inside the app and used for its folder in Photos.
let appName = "Sunpier"

@main
struct SunpierApp: App {
    #if DEBUG
    private let testRun: Void = TestRun.start()
    #endif
    @State private var library = LibraryModel()
    @State private var log = PhotoLog()
    @State private var looks = LookStore()
    @State private var edits = EditLog()
    @State private var clipboard = EditClipboard()
    @State private var pro = ProStore()
    @Environment(\.scenePhase) private var phase
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            TabView(selection: Binding { library.tab } set: { library.pick($0) }) {
                Tab("Cameras", systemImage: "camera", value: .cameras) { CamerasScreen() }
                Tab("Library", systemImage: "photo.on.rectangle.angled", value: .library) { LibraryScreen() }
            }
            .environment(library)
            .environment(log)
            .environment(looks)
            .environment(edits)
            .environment(clipboard)
            .environment(pro)
            .tint(.orange)
            .onChange(of: QuickActions.shared.wanted, initial: true) { _, wanted in
                switch wanted {
                case .camera, .cameras, .add(.files), .open: library.tab = .cameras
                case .photo(let id):
                    library.show([id], closesPhoto: true)
                    QuickActions.shared.wanted = nil
                case .library, .add(.iPhone): library.tab = .library
                case nil: break
                }
            }
            .onOpenURL { QuickActions.shared.open($0) }
            .onChange(of: phase, initial: true) {
                guard phase != .inactive else { return }
                QuickActions.shared.update()
                WidgetUpdates.setCamera(from: library.cameras)
            }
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
