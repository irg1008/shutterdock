#if DEBUG
import Foundation

/// Screen tests share one simulator, since starting Xcode for each one takes minutes.
/// So each test starts the app as if it had just been installed, and with its own folder in Photos.
enum TestRun {
    private static let key = "testRun"
    private static let camerasKey = "simulatedCameras"

    /// Has to come before anything reads a setting. A test that opens the app again keeps its settings.
    static func start() {
        let settings = UserDefaults.standard
        let environment = ProcessInfo.processInfo.environment
        defer { if environment["TEST_RUN"] != nil { settings.set(environment["SIMULATED_CAMERAS"], forKey: camerasKey) } }
        guard let run = environment["TEST_RUN"], settings.string(forKey: key) != run else { return }
        settings.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        try? FileManager.default.removeItem(at: .applicationSupportDirectory)
        if let widgets = WidgetContent.folder { try? FileManager.default.removeItem(at: widgets) }
        settings.set(run, forKey: key)
    }

    /// Which simulated cameras to use. Kept, since a widget can open the app without what the test told it.
    static var cameras: String? { UserDefaults.standard.string(forKey: camerasKey) }

    static var name: String? { UserDefaults.standard.string(forKey: key) }
}
#endif
