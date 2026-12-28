import Photos
import UIKit
import UniformTypeIdentifiers

struct AlbumInfo: Identifiable, Hashable {
    let id: String
    var title: String
    var count: Int
    var videos = 0
}

/// "2 photos", "1 video", or "3 items" when there are both.
nonisolated func countText(_ count: Int, videos: Int) -> String {
    let noun = videos == 0 ? "photo" : videos == count ? "video" : "item"
    return count == 1 ? "1 \(noun)" : "\(count) \(noun)s"
}

/// Photos live in Apple Photos, in a folder named after the app, so they survive the app expiring.
///
/// Everything here is nonisolated: Photos runs its change blocks on its own queue.
nonisolated enum PhotoLibrary {
    static let downloadsTitle = "All downloads"

    /// Albums need full access. With less, photos are still saved but can't be sorted.
    static func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    static var hasFullAccess: Bool { PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized }

    /// Save a JPEG, a RAW, or both as one photo. Or save a video.
    static func save(_ files: [URL]) async throws {
        let album = hasFullAccess ? try await downloadsAlbum() : nil
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            for (index, file) in files.enumerated() {
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = file.lastPathComponent
                let isVideo = UTType(filenameExtension: file.pathExtension)?.conforms(to: .movie) == true
                // A second copy of a long video may not fit on the iPhone.
                options.shouldMoveFile = isVideo
                request.addResource(with: isVideo ? .video : index == 0 ? .photo : .alternatePhoto, fileURL: file, options: options)
            }
            if let album, let photo = request.placeholderForCreatedAsset, let collection = collection(album) {
                PHAssetCollectionChangeRequest(for: collection)?.addAssets([photo] as NSArray)
            }
        }
    }

    // MARK: - Albums

    static func albums() -> [AlbumInfo] {
        guard let folder = folder() else { return [] }
        var albums: [AlbumInfo] = []
        PHCollection.fetchCollections(in: folder, options: nil).enumerateObjects { item, _, _ in
            guard let album = item as? PHAssetCollection else { return }
            let assets = PHAsset.fetchAssets(in: album, options: nil)
            albums.append(AlbumInfo(
                id: album.localIdentifier, title: album.localizedTitle ?? "",
                count: assets.count, videos: assets.countOfAssets(with: .video)
            ))
        }
        return albums
    }

    /// Newest first.
    static func assets(in album: String) -> [PHAsset] {
        guard let collection = collection(album) else { return [] }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(in: collection, options: options)
        return result.objects(at: IndexSet(integersIn: 0..<result.count))
    }

    @discardableResult
    static func createAlbum(_ title: String) async throws -> String {
        let created = Created()
        let known = folder()?.localIdentifier
        try await PHPhotoLibrary.shared().performChanges {
            let album = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                .placeholderForCreatedAssetCollection
            let parent = known.flatMap(list).flatMap { PHCollectionListChangeRequest(for: $0) }
                ?? PHCollectionListChangeRequest.creationRequestForCollectionList(withTitle: appName)
            parent.addChildCollections([album] as NSArray)
            created.id = album.localIdentifier
        }
        return created.id
    }

    static func add(_ assets: [String], to album: String) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let collection = collection(album) else { return }
            let photos = PHAsset.fetchAssets(withLocalIdentifiers: assets, options: nil)
            PHAssetCollectionChangeRequest(for: collection)?.addAssets(photos)
        }
    }

    /// The photos stay in Photos and in the other albums.
    static func remove(_ assets: [String], from album: String) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let collection = collection(album) else { return }
            let photos = PHAsset.fetchAssets(withLocalIdentifiers: assets, options: nil)
            PHAssetCollectionChangeRequest(for: collection)?.removeAssets(photos)
        }
    }

    static func rename(_ album: String, to title: String) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let collection = collection(album) else { return }
            PHAssetCollectionChangeRequest(for: collection)?.title = title
        }
    }

    /// Deletes the album, not its photos.
    static func delete(_ album: String) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let collection = collection(album) else { return }
            PHAssetCollectionChangeRequest.deleteAssetCollections([collection] as NSArray)
        }
    }

    private static func downloadsAlbum() async throws -> String {
        if let known = albums().first(where: { $0.title == downloadsTitle }) { return known.id }
        return try await createAlbum(downloadsTitle)
    }

    private static func folder() -> PHCollectionList? {
        var found: PHCollectionList?
        PHCollectionList.fetchCollectionLists(with: .folder, subtype: .any, options: nil)
            .enumerateObjects { list, _, stop in
                if list.localizedTitle == appName {
                    found = list
                    stop.pointee = true
                }
            }
        return found
    }

    private static func collection(_ id: String) -> PHAssetCollection? {
        PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
    }

    private static func list(_ id: String) -> PHCollectionList? {
        PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [id], options: nil).firstObject
    }

    /// Carries the new album's id out of the change block, which finishes before it is read.
    private final class Created: @unchecked Sendable { var id = "" }

    // MARK: - Pictures

    static func video(for asset: PHAsset) async -> AVAsset? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                continuation.resume(returning: video)
            }
        }
    }

    /// A quick small version first, then a sharp one.
    static func images(for asset: PHAsset, size: CGSize, fill: Bool) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.isNetworkAccessAllowed = true
            let request = PHImageManager.default().requestImage(
                for: asset, targetSize: size, contentMode: fill ? .aspectFill : .aspectFit, options: options
            ) { image, info in
                if let image { continuation.yield(image) }
                if info?[PHImageResultIsDegradedKey] as? Bool != true { continuation.finish() }
            }
            continuation.onTermination = { _ in PHImageManager.default().cancelImageRequest(request) }
        }
    }
}
