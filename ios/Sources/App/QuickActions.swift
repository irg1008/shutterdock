import CameraKit
import SwiftUI

/// The menu of the app's icon on the Home Screen.
@MainActor @Observable
final class QuickActions {
    static let shared = QuickActions()

    enum Action: Equatable {
        case camera(Brand), library, add(ImportSource)
        /// Photos that Photos or Files handed over.
        case open([URL])

        init?(_ type: String) {
            if type == "library" { self = .library }
            else if let source = ImportSource(rawValue: type) { self = .add(source) }
            else if let brand = Brand(rawValue: type) { self = .camera(brand) }
            else { return nil }
        }
    }

    /// The screen that does it sets this back to nil.
    var wanted: Action?

    func pick(_ item: UIApplicationShortcutItem) {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        // An open editor or sheet stays, since it can hold work that isn't saved.
        guard window?.rootViewController?.presentedViewController == nil else { return }
        wanted = Action(item.type)
    }

    /// Several photos arrive one by one.
    func open(_ file: URL) {
        if case .open(let files) = wanted { wanted = .open(files + [file]) } else { wanted = .open([file]) }
    }

    /// iOS keeps these, so they are there before the app opens.
    func update() {
        var items: [UIApplicationShortcutItem] = []
        let settings = UserDefaults.standard
        let added = settings.string(forKey: "brands")?.split(separator: ",").map(String.init)
        if let brand = settings.string(forKey: "lastCamera").flatMap(Brand.init(rawValue:)), added?.contains(brand.rawValue) != false {
            items.append(item(brand.rawValue, String(localized: "Connect to \(brand.name)"), "camera"))
        }
        items.append(item("library", String(localized: "Library"), "photo.on.rectangle.angled"))
        for source in ImportSource.allCases { items.append(item(source.rawValue, source.rawValue.translated, source.symbol)) }
        UIApplication.shared.shortcutItems = items
    }

    private func item(_ type: String, _ title: String, _ symbol: String) -> UIApplicationShortcutItem {
        UIApplicationShortcutItem(type: type, localizedTitle: title, localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: symbol))
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let item = options.shortcutItem { QuickActions.shared.pick(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(
        _ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void
    ) {
        QuickActions.shared.pick(item)
        completionHandler(true)
    }
}
