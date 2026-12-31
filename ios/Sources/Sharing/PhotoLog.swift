import PostKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Where photos were posted, and the notes and descriptions written for them. Kept on this iPhone.
@MainActor @Observable
final class PhotoLog {
    private(set) var records: PhotoRecords
    /// Goes up with every change, so that lists know when to look again.
    private(set) var version = 0
    var problem: String?
    private static let file = URL.applicationSupportDirectory.appending(path: "photos.json")
    private static let earlierKey = "shared"
    /// The file is there but can't be read now, so saving would lose what it holds.
    private let isLocked: Bool

    init() {
        let data = try? Data(contentsOf: Self.file)
        isLocked = data == nil && FileManager.default.fileExists(atPath: Self.file.path)
        if let data {
            do {
                records = try JSONDecoder().decode(PhotoRecords.self, from: data)
            } catch {
                // Saving would write over it, so what can't be read is put aside.
                let aside = Self.file.deletingLastPathComponent().appending(path: "photos-\(Int(Date.now.timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: Self.file, to: aside)
                records = PhotoRecords()
            }
        } else {
            let earlier = UserDefaults.standard.data(forKey: Self.earlierKey)
            records = earlier.flatMap { try? PhotoRecords(earlier: $0) } ?? PhotoRecords()
        }
    }

    func posts(of photo: String) -> [Post] { records.posts[photo] ?? [] }
    func note(for photo: String) -> String? { records.notes[photo] }

    func save(_ post: Post, for photos: [String]) { change { $0.save(post, for: photos) } }
    func remove(_ post: Post, from photo: String) { change { $0.remove(post, from: photo) } }
    func description(for photos: [String]) -> PostKit.Description? { records.description(for: photos) }
    func setDescription(_ description: PostKit.Description, for photos: [String]) { change { $0.setDescription(description, for: photos) } }
    func setNote(_ text: String, for photo: String) { change { $0.setNote(text, for: photo) } }

    private func change(_ work: (inout PhotoRecords) -> Void) {
        var next = records
        work(&next)
        guard next != records else { return }
        guard !isLocked else { return problem = String(localized: "Your posts and notes can't be read right now. Close the app and open it again.") }
        do {
            try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: Self.file, options: .atomic)
            records = next
            version += 1
        } catch {
            problem = String(localized: "Couldn't save that. \(error.localizedDescription)")
        }
    }

    // MARK: - Backup

    var backup: Backup? { records.isEmpty ? nil : (try? JSONEncoder().encode(records)).map(Backup.init) }

    func restore(from file: URL) {
        let isOpen = file.startAccessingSecurityScopedResource()
        defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
        do {
            let backup = try JSONDecoder().decode(PhotoRecords.self, from: Data(contentsOf: file))
            change { $0.add(backup) }
        } catch {
            problem = String(localized: "That file isn't a backup of posts and notes.")
        }
    }

    /// Nil for actions that share nothing, such as saving to Photos.
    nonisolated static func appName(for activity: UIActivity.ActivityType) -> String? {
        let local: [UIActivity.ActivityType] = [
            .saveToCameraRoll, .assignToContact, .print, .addToReadingList, .openInIBooks, .markupAsPDF, .copyToPasteboard,
        ]
        if local.contains(activity) { return nil }
        let id = activity.rawValue.lowercased()
        let known = [
            ("instagram", "Instagram"), ("burbn", "Instagram"), ("tiktok", "TikTok"), ("musically", "TikTok"),
            ("whatsapp", "WhatsApp"), ("telegra", "Telegram"), ("facebook", "Facebook"), ("twitter", "X"), ("tweetie", "X"),
            ("airdrop", "AirDrop"), ("mail", "Mail"), ("message", "Messages"), ("threads", "Threads"),
            ("pinterest", "Pinterest"), ("flickr", "Flickr"), ("discord", "Discord"), ("savetofiles", ""),
        ]
        let name = known.first { id.contains($0.0) }?.1 ?? "Another app"
        return name.isEmpty ? nil : name
    }
}

/// All posts and notes in one file, for `fileExporter`.
nonisolated struct Backup: FileDocument {
    static let readableContentTypes = [UTType.json]
    let data: Data

    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
