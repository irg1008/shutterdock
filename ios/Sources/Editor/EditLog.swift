import Photos
import SwiftUI

/// What this app changed in each photo. Photos itself only says that something changed.
@MainActor @Observable
final class EditLog {
    struct Entry: Codable, Hashable {
        let text: String
        /// Copies saved by earlier versions were finished pictures, which Photos doesn't count as edited.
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
        if asset.hasAdjustments { return entry?.text ?? String(localized: "In another app") }
        return entry?.isCopy == true ? entry?.text : nil
    }

    func add(_ photo: String, _ text: String) {
        entries[photo] = Entry(text: text, isCopy: entries[photo]?.isCopy ?? false)
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }
}
