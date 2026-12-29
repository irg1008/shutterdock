import CoreImage
import EditKit
import Photos
import SwiftUI

/// An edit to use on other photos. It stays after the app closes.
@MainActor @Observable
final class EditClipboard {
    private(set) var edit: PhotoEdit?
    private static let key = "copiedEdit"

    init() { edit = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(PhotoEdit.self, from: $0) } }

    func copy(_ edit: PhotoEdit) {
        self.edit = edit
        UserDefaults.standard.set(try? JSONEncoder().encode(edit), forKey: Self.key)
    }
}

/// Changes many photos at once.
@MainActor @Observable
final class BatchEdit {
    private(set) var progress: (done: Int, count: Int)?
    var message: String?
    private var task: Task<Void, Never>?
    /// Photos asks before changing the iPhone's own photos, once for each group. Larger ones would need much storage.
    private static let groupSize = 20

    func cancel() { task?.cancel() }

    /// Copies an edit from a photo that this app changed.
    func copy(from asset: PHAsset, to clipboard: EditClipboard) {
        Task {
            if let edit = await PhotoSource.open(asset)?.edit { clipboard.copy(edit) } else { message = String(localized: "\(appName) didn't edit this photo, so there is nothing to copy.") }
        }
    }

    func paste(_ edit: PhotoEdit, onto assets: [PHAsset], looks: LookStore, log: EditLog, library: LibraryModel) {
        var copied = edit
        var problem: String?
        if let look = copied.look, looks.cube(look) == nil {
            copied.look = nil
            problem = String(localized: "The copied look was deleted, so the photos got the rest of the edit.")
        }
        apply(ManyEdits(pasting: copied), to: assets, looks: looks, log: log, library: library, problem: problem)
    }

    /// The edits are for these photos, in this order.
    func apply(_ many: ManyEdits, to assets: [PHAsset], looks: LookStore, log: EditLog, library: LibraryModel, problem: String? = nil) {
        let photos = assets.enumerated().filter { place, asset in
            guard asset.mediaType == .image else { return false }
            // The ones that never opened in the editor get what was changed for all.
            return many.photos[place].map { $0.edit != $0.own } ?? many.changesAll
        }
        guard task == nil, !photos.isEmpty else { return }
        progress = (0, photos.count)
        task = Task {
            let missed = await run(many, photos.map { ($0.offset, $0.element) }, looks, log) ?? problem
            if Task.isCancelled { message = String(localized: "Stopped. The photos that were done keep the edit.") } else if let missed { message = missed }
            progress = nil
            task = nil
            library.reload()
        }
    }

    /// Returns what went wrong, if anything did.
    private func run(_ many: ManyEdits, _ photos: [(place: Int, asset: PHAsset)], _ looks: LookStore, _ log: EditLog) async -> String? {
        let context = CIContext(options: [.cacheIntermediates: false])
        var failed = 0
        // Many photos in a row often have the same colors.
        var known: (color: ColorEdit, look: String?, strength: Double, value: Grade)?
        for start in stride(from: 0, to: photos.count, by: Self.groupSize) {
            var ready: [PhotoSource.Change] = []
            for (place, asset) in photos[start..<min(start + Self.groupSize, photos.count)] {
                guard !Task.isCancelled else { return nil }
                defer { progress?.done += 1 }
                guard let source = await Task.detached(priority: .userInitiated, operation: { await PhotoSource.open(asset) }).value else {
                    failed += 1
                    continue
                }
                let own = source.edit ?? PhotoEdit()
                var new: PhotoEdit
                if let photo = many.photos[place] {
                    new = photo.edit
                } else {
                    let usesAuto = many.usesAuto
                    let balance = await Task.detached(priority: .userInitiated) { () -> ColorEdit in
                        // The size that the editor shows, for the same result.
                        guard usesAuto, let photo = source.image(longestSide: 2200) else { return ColorEdit() }
                        return ColorEdit().balanced(for: photo, with: context)
                    }.value
                    // Reading it takes time, so only for a frame that shows it.
                    let caption = many.usesCaption ? await PhotoLibrary.caption(of: asset.localIdentifier) : nil
                    new = many.changed(own: own, balance: balance, caption: caption).edit
                }
                let look = new.look.flatMap(looks.cube)
                if look == nil { new.look = nil }
                guard new != own else { continue }
                let edit = new
                let grade: Grade
                if let known, known.color == edit.color, known.look == edit.look, known.strength == edit.strength {
                    grade = known.value
                } else {
                    grade = await Task.detached(priority: .userInitiated) { Grade(edit, look: look) }.value
                    known = (edit.color, edit.look, edit.strength, grade)
                }
                let change = await Task.detached(priority: .userInitiated) { try? source.change(edit, grade: grade, with: context) }.value
                if let change { ready.append(change) } else { failed += 1 }
            }
            guard !Task.isCancelled else { return nil }
            guard !ready.isEmpty else { continue }
            do {
                let changes = ready
                try await Task.detached(priority: .userInitiated) { try await PhotoSource.apply(changes) }.value
                for change in changes { log.add(change.asset.localIdentifier, change.edit) }
            } catch {
                return (error as? PHPhotosError)?.code == .userCancelled ? nil : error.localizedDescription
            }
        }
        if failed > 0 { return String(localized: "Some photos couldn't be opened (\(failed)), so they didn't change.") }
        return nil
    }
}

extension PhotoLibrary {
    /// The camera and its settings, for a frame. Nil when the photo's file doesn't say.
    static func caption(of photo: String) async -> Frame.Caption? {
        guard let details = await details(of: photo), details.camera != nil || !details.summary.isEmpty else { return nil }
        return Frame.Caption(title: details.camera ?? "", line: details.summary.joined(separator: "   "))
    }
}
