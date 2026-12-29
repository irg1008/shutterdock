import Photos
import SwiftUI

/// The app's icon, what it may use, help, and what it is made of.
struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(LibraryModel.self) private var library

    private static let repository = "https://github.com/irg1008/shutterdock"

    var body: some View {
        NavigationStack {
            Form {
                Section("App icon") { AppIconPicker() }
                Section {
                    LabeledContent("Photos") { Text(photos) }
                    Button("Open iPhone Settings", systemImage: "gear") {
                        if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                    }
                } header: {
                    Text("Access")
                } footer: {
                    Text("Change what \(appName) may use there: Photos, and the local network to reach your cameras.")
                }
                Section("Help") {
                    link("What's new", "sparkles", "/releases")
                    link("Which cameras work", "camera", "/blob/main/CAMERAS.md")
                    link("Tell us about your camera", "checkmark.seal", "/issues/new?template=camera.yml")
                    link("Report a problem", "ladybug", "/issues/new?template=bug.yml")
                }
                Section {
                    Label("Your photos stay on your iPhone", systemImage: "hand.raised")
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("\(appName) has no account, no ads and no tracking. It only talks to your cameras, over their own wifi, and sends nothing to anyone. Photos leave your iPhone only when you share them.")
                }
                Section {
                    link("Source code and license", "chevron.left.forwardslash.chevron.right", "")
                } header: {
                    Text("About")
                } footer: {
                    Text("Camera and brand names belong to their owners, who have no part in this app.\n\n\(version)")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } } }
        }
    }

    private var photos: LocalizedStringKey {
        switch library.access {
        case .authorized: "All photos"
        case .limited: "Some photos"
        case .notDetermined: "Not asked yet"
        default: "Off"
        }
    }

    private var version: String {
        let about = Bundle.main.infoDictionary
        return "\(appName) \(about?["CFBundleShortVersionString"] ?? "") (\(about?["CFBundleVersion"] ?? ""))"
    }

    @ViewBuilder private func link(_ title: LocalizedStringKey, _ symbol: String, _ path: String) -> some View {
        if let page = URL(string: Self.repository + path) {
            Link(destination: page) { Label(title, systemImage: symbol) }
        }
    }
}
