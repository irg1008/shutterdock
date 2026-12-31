import Foundation

/// Where and when a photo was posted. Photos that went out together hold the same post.
public struct Post: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    /// Such as "Instagram", or whatever app or place it was.
    public var app: String
    public var link: URL?
    public var date: Date

    public init(id: UUID = UUID(), app: String, link: URL? = nil, date: Date = .now) {
        self.id = id
        self.app = app
        self.link = link
        self.date = date
    }

    public var network: Network? { Network(rawValue: app) }
}

/// What goes under a photo when it's posted. A network can have its own version.
public struct Description: Codable, Equatable, Sendable {
    public private(set) var text = ""
    /// By the network's name.
    private var versions: [String: String] = [:]

    public init(_ text: String = "") { self.text = text }

    public var networks: [Network] { Network.allCases.filter { versions[$0.rawValue] != nil } }

    /// Without a network, or where it has no version of its own, the text for everywhere.
    public subscript(network: Network?) -> String {
        get { network.flatMap { versions[$0.rawValue] } ?? text }
        set {
            guard let network else { return text = newValue }
            versions[network.rawValue] = newValue == text ? nil : newValue
        }
    }

    public mutating func useText(on network: Network) { versions[network.rawValue] = nil }

    /// Nil when nothing is left.
    var trimmed: Description? {
        func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        var next = Description(trim(text))
        for network in networks { next[network] = trim(self[network]) }
        return next.text.isEmpty && next.versions.isEmpty ? nil : next
    }
}

extension Network {
    /// How many characters fit, where a long text gets cut or refused.
    public var limit: Int? {
        switch self {
        case .instagram: 2200
        case .threads: 500
        case .x: 280
        default: nil
        }
    }
}

/// What the user wrote down about their photos, by each photo's id in Photos.
public struct PhotoRecords: Codable, Equatable, Sendable {
    public private(set) var posts: [String: [Post]] = [:]
    public private(set) var notes: [String: String] = [:]
    public private(set) var descriptions: [String: Description] = [:]

    public init() {}

    /// Files from before 1.1 have no descriptions.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        posts = try values.decode([String: [Post]].self, forKey: .posts)
        notes = try values.decode([String: String].self, forKey: .notes)
        descriptions = try values.decodeIfPresent([String: Description].self, forKey: .descriptions) ?? [:]
    }

    /// Earlier versions only kept the app and the date.
    public init(earlier data: Data) throws {
        struct Entry: Decodable { let app: String; let date: Date }
        posts = try JSONDecoder().decode([String: [Entry]].self, from: data).mapValues { entries in
            entries.map { Post(app: $0.app == "Marked by you" ? "Another app" : $0.app, date: $0.date) }
        }
    }

    public var isEmpty: Bool { posts.isEmpty && notes.isEmpty && descriptions.isEmpty }

    /// Adds a post to these photos. A post that is already there changes in all its photos.
    public mutating func save(_ post: Post, for photos: [String]) {
        for (photo, old) in posts {
            if let index = old.firstIndex(where: { $0.id == post.id }) { posts[photo]?[index] = post }
        }
        for photo in photos where posts[photo]?.contains(where: { $0.id == post.id }) != true {
            posts[photo, default: []].append(post)
        }
    }

    /// Other photos of the same post keep it.
    public mutating func remove(_ post: Post, from photo: String) {
        posts[photo]?.removeAll { $0.id == post.id }
        if posts[photo]?.isEmpty == true { posts[photo] = nil }
    }

    /// An empty text removes the note.
    public mutating func setNote(_ text: String, for photo: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        notes[photo] = text.isEmpty ? nil : text
    }

    /// The first of these photos that has one decides, since photos that go out together share a description.
    public func description(for photos: [String]) -> Description? {
        photos.lazy.compactMap { descriptions[$0] }.first
    }

    /// A photo that already had a different one keeps it. An empty description is removed.
    public mutating func setDescription(_ description: Description, for photos: [String]) {
        let shown = self.description(for: photos)
        for photo in photos where descriptions[photo] == nil || descriptions[photo] == shown {
            descriptions[photo] = description.trimmed
        }
    }

    /// Adds what a backup has and these don't. Never replaces a text.
    public mutating func add(_ backup: PhotoRecords) {
        for (photo, saved) in backup.posts {
            let known = Set(posts[photo, default: []].map(\.id))
            posts[photo, default: []] += saved.filter { !known.contains($0.id) }
        }
        notes.merge(backup.notes) { mine, _ in mine }
        descriptions.merge(backup.descriptions) { mine, _ in mine }
    }
}
