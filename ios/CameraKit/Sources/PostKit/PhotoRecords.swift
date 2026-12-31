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

/// What the user wrote down about their photos, by each photo's id in Photos.
public struct PhotoRecords: Codable, Equatable, Sendable {
    public private(set) var posts: [String: [Post]] = [:]
    public private(set) var notes: [String: String] = [:]

    public init() {}

    /// Earlier versions only kept the app and the date.
    public init(earlier data: Data) throws {
        struct Entry: Decodable { let app: String; let date: Date }
        posts = try JSONDecoder().decode([String: [Entry]].self, from: data).mapValues { entries in
            entries.map { Post(app: $0.app == "Marked by you" ? "Another app" : $0.app, date: $0.date) }
        }
    }

    public var isEmpty: Bool { posts.isEmpty && notes.isEmpty }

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

    /// Adds what a backup has and these don't. Never replaces a note.
    public mutating func add(_ backup: PhotoRecords) {
        for (photo, saved) in backup.posts {
            let known = Set(posts[photo, default: []].map(\.id))
            posts[photo, default: []] += saved.filter { !known.contains($0.id) }
        }
        notes.merge(backup.notes) { mine, _ in mine }
    }
}
