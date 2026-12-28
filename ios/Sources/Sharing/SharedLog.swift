import SwiftUI

/// Which photos were shared from here, when, and with which app.
@MainActor @Observable
final class SharedLog {
    struct Entry: Codable, Hashable {
        let app: String
        let date: Date
    }

    private(set) var entries: [String: [Entry]]
    private static let key = "shared"

    init() {
        let data = UserDefaults.standard.data(forKey: Self.key)
        entries = data.flatMap { try? JSONDecoder().decode([String: [Entry]].self, from: $0) } ?? [:]
    }

    func add(_ photos: [String], app: String) {
        for photo in photos { entries[photo, default: []].append(Entry(app: app, date: .now)) }
        save()
    }

    func clear(_ photos: [String]) {
        for photo in photos { entries[photo] = nil }
        save()
    }

    /// Such as "Instagram, 28 Dec 2026".
    func text(for photo: String) -> String? {
        guard let entries = entries[photo], !entries.isEmpty else { return nil }
        return entries.map { "\($0.app), \($0.date.formatted(date: .abbreviated, time: .omitted))" }.joined(separator: "\n")
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.key) }

    /// Nil for actions that share nothing, such as saving to Photos.
    static func appName(for activity: UIActivity.ActivityType) -> String? {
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
