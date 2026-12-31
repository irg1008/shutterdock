import Foundation

/// What the widgets show. The app writes it to a folder that both can read, since a widget has too little memory to open photos itself.
struct WidgetContent: Codable, Equatable, Sendable {
    struct Photo: Codable, Equatable, Sendable {
        /// Its id in Photos.
        let id: String
        /// An edit gives a photo another look with the same id.
        let changed: Date?
        /// The name of its small copy.
        let file: String
    }

    struct Camera: Codable, Equatable, Sendable {
        /// How the app calls its brand.
        let id: String
        let brand: String
        /// Such as "X30". Nil until a photo tells.
        let model: String?

        var name: String { model.map { "\(brand) \($0)" } ?? brand }
    }

    /// Newest first, three at most.
    var photos: [Photo] = []
    /// The camera that was used last.
    var camera: Camera?
    /// Those a widget can be set to.
    var cameras: [Camera] = []

    /// Nil when the app was signed without its group.
    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.sunpier.app")?.appending(path: "Widgets")
    }

    static func load() -> WidgetContent {
        guard let folder, let data = try? Data(contentsOf: folder.appending(path: "content.json")) else { return WidgetContent() }
        return (try? JSONDecoder().decode(WidgetContent.self, from: data)) ?? WidgetContent()
    }

    /// Photos that are no longer shown lose their small copy.
    func save() throws {
        guard let folder = Self.folder else { return }
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: folder.appending(path: "content.json"), options: .atomic)
        let kept = Set(photos.map(\.file) + ["content.json"])
        for file in try files.contentsOfDirectory(atPath: folder.path) where !kept.contains(file) {
            try files.removeItem(at: folder.appending(path: file))
        }
    }
}

/// What a tap on a widget opens. iOS hands these to the app itself, so no other app can use them.
enum WidgetLink {
    /// Without an id, the camera that was used last.
    case camera(String?), photo(String)

    var url: URL {
        var parts = URLComponents()
        parts.scheme = "sunpier"
        switch self {
        case .camera(let id):
            parts.host = "camera"
            if let id { parts.queryItems = [URLQueryItem(name: "id", value: id)] }
        case .photo(let id): (parts.host, parts.queryItems) = ("photo", [URLQueryItem(name: "id", value: id)])
        }
        return parts.url!
    }

    init?(_ url: URL) {
        guard url.scheme == "sunpier", let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let id = parts.queryItems?.first { $0.name == "id" }?.value
        switch parts.host {
        case "camera": self = .camera(id)
        case "photo":
            guard let id else { return nil }
            self = .photo(id)
        default: return nil
        }
    }
}
