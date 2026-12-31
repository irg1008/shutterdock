import CameraKit
import Photos
import UIKit
import WidgetKit

/// Tells the widgets about new photos and about the cameras.
@MainActor
enum WidgetUpdates {
    static func setCamera(from owned: [OwnedCamera]) {
        var content = WidgetContent.load()
        func camera(_ brand: Brand) -> WidgetContent.Camera {
            let start = "\(brand.name) "
            let model = owned.first { $0.name.hasPrefix(start) }.map { String($0.name.dropFirst(start.count)) }
            return WidgetContent.Camera(id: brand.rawValue, brand: brand.name, model: model)
        }
        let last = QuickActions.lastBrand
        content.camera = last.map(camera)
        content.cameras = (QuickActions.addedBrands ?? last.map { [$0] } ?? []).map(camera)
        if !PhotoLibrary.hasFullAccess { content.photos = [] }
        save(content)
    }

    static func setPhotos(from album: String?) async {
        guard let folder = WidgetContent.folder else { return }
        let old = WidgetContent.load().photos
        var photos: [WidgetContent.Photo] = []
        for asset in album.map({ PhotoLibrary.assets(in: $0).prefix(3) }) ?? [] {
            if let known = old.first(where: { $0.id == asset.localIdentifier && $0.changed == asset.modificationDate }) {
                photos.append(known)
                continue
            }
            // Sharp enough for the large photo of the widget on every iPhone.
            guard let image = await PhotoLibrary.square(of: asset, side: 540), let jpeg = image.jpegData(compressionQuality: 0.85) else { continue }
            // Photos changed again, and the next search is on its way.
            guard !Task.isCancelled else { return }
            let photo = WidgetContent.Photo(id: asset.localIdentifier, changed: asset.modificationDate, file: "\(UUID().uuidString).jpg")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? jpeg.write(to: folder.appending(path: photo.file))
            photos.append(photo)
        }
        guard !Task.isCancelled else { return }
        var content = WidgetContent.load()
        content.photos = photos
        save(content)
    }

    private static func save(_ content: WidgetContent) {
        guard content != WidgetContent.load() else { return }
        try? content.save()
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }
}
