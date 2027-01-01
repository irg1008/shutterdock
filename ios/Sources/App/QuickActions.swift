import CameraKit
import SwiftUI

/// What the menu of the app's icon, the widgets and the button in Control Center ask for.
@MainActor @Observable
final class QuickActions {
    static let shared = QuickActions()

    enum Action: Equatable {
        case camera(Brand), cameras, library, photo(String), add(ImportSource)
        /// Photos that Photos or Files handed over.
        case open([URL])

        init?(_ type: String) {
            if type == "library" { self = .library }
            else if let source = ImportSource(rawValue: type) { self = .add(source) }
            else if let brand = Brand(rawValue: type) { self = .camera(brand) }
            else { return nil }
        }

        /// Without a camera yet, the screen that offers them.
        @MainActor static var lastCamera: Action { QuickActions.lastBrand.map(Action.camera) ?? .cameras }
    }

    /// Nil before one was added or removed.
    static var addedBrands: [Brand]? {
        UserDefaults.standard.string(forKey: "brands")?.split(separator: ",").compactMap { Brand(rawValue: String($0)) }
    }

    /// Nil when none was used, or when it was removed.
    static var lastBrand: Brand? {
        guard let brand = UserDefaults.standard.string(forKey: "lastCamera").flatMap(Brand.init(rawValue:)), addedBrands?.contains(brand) != false else { return nil }
        return brand
    }

    /// The screen that does it sets this back to nil.
    var wanted: Action?

    func pick(_ item: UIApplicationShortcutItem) {
        if let action = Action(item.type) { pick(action) }
    }

    func pick(_ action: Action) {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        // An open editor or sheet stays, since it can hold work that isn't saved.
        guard window?.rootViewController?.presentedViewController == nil else { return }
        wanted = action
    }

    /// A file, or what a widget links to.
    func open(_ url: URL) {
        if url.isFileURL { return add(url) }
        switch WidgetLink(url) {
        case .camera(let id):
            // A widget can still ask for a camera that was removed.
            let brand = id.flatMap(Brand.init(rawValue:)).flatMap { Self.addedBrands?.contains($0) != false ? $0 : nil }
            pick(brand.map(Action.camera) ?? .lastCamera)
        case .photo(let id): pick(.photo(id))
        case nil: break
        }
    }

    /// Several photos arrive one by one.
    private func add(_ file: URL) {
        if case .open(let files) = wanted { wanted = .open(files + [file]) } else { wanted = .open([file]) }
    }

    /// iOS keeps these, so they are there before the app opens.
    func update() {
        var items: [UIApplicationShortcutItem] = []
        if let brand = Self.lastBrand {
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

    /// Upright, except on a display with room for two things at once.
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        guard let traits = window?.traitCollection, traits.horizontalSizeClass == .regular, traits.verticalSizeClass == .regular else { return .portrait }
        return .allButUpsideDown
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
