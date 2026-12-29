import EditKit
import Photos
import SwiftUI

/// What this app changed in each photo. Photos itself only says that something changed.
@MainActor @Observable
final class EditLog {
    struct Entry: Codable, Hashable {
        let text: String
        /// Copies saved by earlier versions were finished pictures, which Photos doesn't count as edited.
        let isCopy: Bool
        /// Missing in edits from before 1.0.
        var look: String?
    }

    private var entries: [String: Entry]
    private static let key = "edits"

    init() {
        let data = UserDefaults.standard.data(forKey: Self.key)
        entries = data.flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    /// Nil for photos that this app didn't change. Photos also counts portraits and Apple's styles as edited, straight from the camera.
    func text(for asset: PHAsset) -> String? {
        guard let entry = entries[asset.localIdentifier], asset.hasAdjustments || entry.isCopy, !entry.text.isEmpty else { return nil }
        return entry.text
    }

    /// Every look that was used.
    var looks: [String] { Set(entries.values.compactMap(\.look)).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    /// The name of the look on a photo.
    func look(of asset: PHAsset) -> String? { text(for: asset) == nil ? nil : entries[asset.localIdentifier]?.look }

    /// For an edit that this app made and no longer knows about.
    func recover(_ asset: PHAsset, _ edit: PhotoEdit) {
        if entries[asset.localIdentifier] == nil { add(asset.localIdentifier, edit) }
    }

    func add(_ photo: String, _ edit: PhotoEdit) {
        entries[photo] = Entry(text: edit.summary, isCopy: entries[photo]?.isCopy ?? false, look: edit.lookName)
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }
}
