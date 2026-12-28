import SwiftUI

@main
struct WifiCamApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    /// Changes with every GitHub build, to tell whether an update really installed.
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"

    var body: some View {
        ContentUnavailableView(
            "It works",
            systemImage: "camera",
            description: Text("Wifi Cam is installed. Build \(build)")
        )
    }
}
