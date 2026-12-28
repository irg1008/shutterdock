import Photos
import SwiftUI

/// What this app changed in each photo. Photos itself only says that something changed.
@MainActor @Observable
final class EditLog {
    struct Entry: Codable, Hashable {
        let text: String
        /// A copy is a new photo, so Photos doesn't count it as edited.
        let isCopy: Bool
    }

    private var entries: [String: Entry]
    private static let key = "edits"

    init() {
        let data = UserDefaults.standard.data(forKey: Self.key)
        entries = data.flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    /// Nil for photos as the camera made them.
    func text(for asset: PHAsset) -> String? {
        let entry = entries[asset.localIdentifier]
        if asset.hasAdjustments { return entry?.text ?? "In another app" }
        return entry?.isCopy == true ? entry?.text : nil
    }

    func add(_ photo: String, _ text: String, isCopy: Bool) {
        let wasCopy = entries[photo]?.isCopy ?? false
        entries[photo] = Entry(text: text, isCopy: isCopy || wasCopy)
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }
}
