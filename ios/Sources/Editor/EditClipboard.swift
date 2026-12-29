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
        apply(EditorModel.Many(edit: edit, isForAll: true, crops: [:]), to: assets, looks: looks, log: log, library: library)
    }

    func apply(_ many: EditorModel.Many, to assets: [PHAsset], looks: LookStore, log: EditLog, library: LibraryModel) {
        let photos = assets.filter { $0.mediaType == .image && (many.isForAll || many.crops[$0.localIdentifier] != nil) }
        guard task == nil, !photos.isEmpty else { return }
        progress = (0, photos.count)
        task = Task {
            let missed = await run(many, photos, looks, log)
            if Task.isCancelled { message = String(localized: "Stopped. The photos that were done keep the edit.") } else if let missed { message = missed }
            progress = nil
            task = nil
            library.reload()
        }
    }

    /// Returns what went wrong, if anything did.
    private func run(_ many: EditorModel.Many, _ photos: [PHAsset], _ looks: LookStore, _ log: EditLog) async -> String? {
        var copied = many.edit
        var problem: String?
        let base = copied.look.flatMap(looks.cube)
        if copied.look != nil, base == nil {
            copied.look = nil
            problem = String(localized: "The copied look was deleted, so the photos got the rest of the edit.")
        }
        let edit = copied
        let grade = await Task.detached(priority: .userInitiated) { Grade(edit, look: base) }.value
        let context = CIContext(options: [.cacheIntermediates: false])
        var failed = 0
        for start in stride(from: 0, to: photos.count, by: Self.groupSize) {
            var ready: [PhotoSource.Change] = []
            for asset in photos[start..<min(start + Self.groupSize, photos.count)] {
                guard !Task.isCancelled else { return nil }
                let caption = await Self.caption(of: asset, for: copied)
                let source = await Task.detached(priority: .userInitiated) { await PhotoSource.open(asset) }.value
                var own = source?.edit ?? PhotoEdit()
                if let crop = many.crops[asset.localIdentifier] { own.crop = crop }
                let new = many.isForAll ? edit.pasted(onto: own, caption: caption) : own
                let isShared = many.isForAll && !many.isAuto
                let look = isShared ? nil : new.look.flatMap(looks.cube)
                let change = await Task.detached(priority: .userInitiated) { () -> PhotoSource.Change? in
                    guard !isShared else { return try? source?.change(new, grade: grade, with: context) }
                    var new = new
                    // The size that the editor shows, for the same result.
                    if many.isAuto, let photo = source?.image(longestSide: 2200) { new.color = new.color.balanced(for: photo, with: context) }
                    return try? source?.change(new, grade: Grade(new, look: look), with: context)
                }.value
                if let change { ready.append(change) } else { failed += 1 }
                progress?.done += 1
            }
            guard !Task.isCancelled else { return nil }
            do {
                let changes = ready
                try await Task.detached(priority: .userInitiated) { try await PhotoSource.apply(changes) }.value
                for change in changes { log.add(change.asset.localIdentifier, change.edit) }
            } catch {
                return (error as? PHPhotosError)?.code == .userCancelled ? nil : error.localizedDescription
            }
        }
        if failed > 0 { return String(localized: "Some photos couldn't be opened (\(failed)), so they didn't change.") }
        return problem
    }

    /// Reading it takes time, so only for a frame that shows it.
    private static func caption(of asset: PHAsset, for edit: PhotoEdit) async -> Frame.Caption? {
        guard edit.frame.caption != nil else { return nil }
        return await PhotoLibrary.caption(of: asset.localIdentifier)
    }
}

extension PhotoLibrary {
    /// The camera and its settings, for a frame. Nil when the photo's file doesn't say.
    static func caption(of photo: String) async -> Frame.Caption? {
        guard let details = await details(of: photo), details.camera != nil || !details.summary.isEmpty else { return nil }
        return Frame.Caption(title: details.camera ?? "", line: details.summary.joined(separator: "   "))
    }
}
