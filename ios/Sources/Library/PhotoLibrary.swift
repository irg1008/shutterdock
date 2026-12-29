import CameraKit
import ImageIO
import Photos
import Synchronization
import UIKit
import UniformTypeIdentifiers

struct AlbumInfo: Identifiable, Hashable {
    let id: String
    var title: String
    var count: Int
    var videos = 0
}

/// A camera that took some of the downloaded photos.
struct OwnedCamera: Identifiable, Hashable, Sendable {
    let name: String
    var count = 0
    var videos = 0
    /// The id in Photos of its newest photo.
    let newest: String
    var id: String { name }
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

    /// Save a JPEG, a RAW, or both as one photo. Or save a video. Returns its id in Photos.
    /// An edit goes on top of the photo, so it can be changed or undone later.
    static func save(
        _ files: [URL], from camera: String, keepsOriginals: Bool = false, taken: Date? = nil,
        edit: (settings: PHAdjustmentData, picture: URL)? = nil
    ) async throws -> String {
        let album = hasFullAccess ? try await downloadsAlbum() : nil
        let saved = Created()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            if let taken { request.creationDate = taken }
            for (index, file) in files.enumerated() {
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = file.lastPathComponent
                let isVideo = UTType(filenameExtension: file.pathExtension)?.conforms(to: .movie) == true
                // A second copy of a long video may not fit on the iPhone.
                options.shouldMoveFile = isVideo && !keepsOriginals
                request.addResource(with: isVideo ? .video : index == 0 ? .photo : .alternatePhoto, fileURL: file, options: options)
            }
            guard let photo = request.placeholderForCreatedAsset else { return }
            saved.id = photo.localIdentifier
            if let edit {
                let output = PHContentEditingOutput(placeholderForCreatedAsset: photo)
                output.adjustmentData = edit.settings
                do {
                    try FileManager.default.copyItem(at: edit.picture, to: output.renderedContentURL(for: .jpeg))
                    request.contentEditingOutput = output
                } catch {
                    saved.problem = error
                }
            }
            if let album, let collection = collection(album) {
                PHAssetCollectionChangeRequest(for: collection)?.addAssets([photo] as NSArray)
            }
        }
        remember([saved.id: camera])
        if let problem = saved.problem { throw problem }
        return saved.id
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

    /// iOS asks first, and keeps them in Recently Deleted for a while. Returns false when the answer was no.
    static func deletePhotos(_ assets: [String]) async throws -> Bool {
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(PHAsset.fetchAssets(withLocalIdentifiers: assets, options: nil))
            }
            return true
        } catch let error as PHPhotosError where error.code == .userCancelled {
            return false
        }
    }

    static func rename(_ album: String, to title: String) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let collection = collection(album) else { return }
            PHAssetCollectionChangeRequest(for: collection)?.title = title
        }
    }

    /// Deletes the album, not its photos. iOS asks first. Returns false when the answer was no.
    static func delete(_ album: String) async throws -> Bool {
        do {
            try await PHPhotoLibrary.shared().performChanges {
                guard let collection = collection(album) else { return }
                PHAssetCollectionChangeRequest.deleteAssetCollections([collection] as NSArray)
            }
            return true
        } catch let error as PHPhotosError where error.code == .userCancelled {
            return false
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
    private final class Created: @unchecked Sendable {
        var id = ""
        var problem: (any Error)?
    }

    // MARK: - Details

    /// The camera of each photo. Photos doesn't tell, so it comes from the download or from the file.
    static func cameras(of assets: [String]) async -> [String: String] {
        let known = UserDefaults.standard.dictionary(forKey: camerasKey) as? [String: String] ?? [:]
        var found: [String: String] = [:]
        for asset in assets where known[asset] == nil {
            if Task.isCancelled { break }
            found[asset] = await details(of: asset)?.camera
        }
        remember(found)
        return known.merging(found) { $1 }
    }

    /// The camera of the newest photo comes first.
    static func ownedCameras(in album: String) async -> [OwnedCamera] {
        let photos = assets(in: album).map { (id: $0.localIdentifier, isVideo: $0.mediaType == .video) }
        let names = await cameras(of: photos.map(\.id))
        var found: [OwnedCamera] = []
        for photo in photos {
            guard let name = names[photo.id] else { continue }
            let index = found.firstIndex { $0.name == name } ?? found.endIndex
            if index == found.endIndex { found.append(OwnedCamera(name: name, newest: photo.id)) }
            found[index].count += 1
            if photo.isVideo { found[index].videos += 1 }
        }
        return found
    }

    private static let camerasKey = "cameras"

    private static func remember(_ cameras: [String: String]) {
        guard !cameras.isEmpty else { return }
        let known = UserDefaults.standard.dictionary(forKey: camerasKey) as? [String: String] ?? [:]
        UserDefaults.standard.set(known.merging(cameras) { $1 }, forKey: camerasKey)
    }

    /// What the start of a photo says. Nil for videos.
    static func camera(of file: URL) async -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 65536)).flatMap { ShotDetails($0) }?.camera
    }

    static func names(of asset: PHAsset) -> [String] {
        PHAssetResource.assetResources(for: asset).map(\.originalFilename)
    }

    /// How a photo was taken, or nil for videos.
    static func details(of asset: String) async -> ShotDetails? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [asset], options: nil).firstObject,
            let file = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .photo })
        else { return nil }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        let start = Beginning()
        return ShotDetails(await withCheckedContinuation { continuation in
            PHAssetResourceManager.default().requestData(for: file, options: options) { part in
                if let data = start.add(part) { continuation.resume(returning: data) }
            } completionHandler: { _ in
                if let data = start.finish() { continuation.resume(returning: data) }
            }
        })
    }

    /// Collects the start of a file, and hands it over once.
    private final class Beginning: Sendable {
        private let state = Mutex<Data?>(Data())

        func add(_ part: Data) -> Data? {
            let isEnough = state.withLock { data in
                data?.append(part)
                return (data?.count ?? 0) >= 65536
            }
            return isEnough ? finish() : nil
        }

        func finish() -> Data? {
            state.withLock { data in
                defer { data = nil }
                return data
            }
        }
    }

    // MARK: - Pictures

    /// Photos hands over a video that nothing else uses, but the compiler can't know that.
    struct Video: @unchecked Sendable { let asset: AVAsset }

    static func video(for asset: PHAsset) async -> Video? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                continuation.resume(returning: video.map(Video.init))
            }
        }
    }

    /// As it looks now, with any edits.
    static func image(of asset: PHAsset, longestSide: Double) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: longestSide, height: longestSide), contentMode: .aspectFit, options: options
            ) { image, _ in continuation.resume(returning: image) }
        }
    }

    /// A JPEG as the photo looks now, with how it was taken. Where it was taken is left out unless asked for.
    static func writeJPEG(_ asset: PHAsset, to file: URL, longestSide: Double?, keepsPlace: Bool) async throws {
        let options = PHImageRequestOptions()
        options.version = .current
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        let (data, name) = await withCheckedContinuation { (continuation: CheckedContinuation<(Data?, String?), Never>) in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, type, _, _ in
                continuation.resume(returning: (data, type))
            }
        }
        let type = name.flatMap { UTType($0) }
        if let data, type?.conforms(to: .rawImage) != true, let source = CGImageSourceCreateWithData(data as CFData, nil) {
            if type == .jpeg, longestSide == nil {
                if keepsPlace { return try data.write(to: file) }
                // Copies the pixels as they are, so nothing gets worse.
                let changes = [kCGImageMetadataShouldExcludeGPS: true] as CFDictionary
                if let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil),
                    CGImageDestinationCopyImageSource(target, source, changes, nil) { return }
            }
            if writeSmaller(source, to: file, longestSide: longestSide ?? 100_000, keepsPlace: keepsPlace) { return }
        }
        guard let image = await image(of: asset, longestSide: longestSide ?? 12000), let jpeg = image.jpegData(compressionQuality: 0.92) else {
            throw CocoaError(.fileReadUnknown)
        }
        try jpeg.write(to: file)
    }

    private static func writeSmaller(_ source: CGImageSource, to file: URL, longestSide: Double, keepsPlace: Bool) -> Bool {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(longestSide),
        ]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return false }
        let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        var kept: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9, kCGImagePropertyOrientation: 1]
        if var exif = all[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = picture.width
            exif[kCGImagePropertyExifPixelYDimension] = picture.height
            kept[kCGImagePropertyExifDictionary] = exif
        }
        if var tiff = all[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            // The picture is already upright.
            tiff[kCGImagePropertyTIFFOrientation] = 1
            kept[kCGImagePropertyTIFFDictionary] = tiff
        }
        if keepsPlace { kept[kCGImagePropertyGPSDictionary] = all[kCGImagePropertyGPSDictionary] }
        CGImageDestinationAddImage(target, picture, kept as CFDictionary)
        return CGImageDestinationFinalize(target)
    }

    static func export(_ asset: PHAsset, to file: URL) async throws -> URL {
        guard let resource = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .video }) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: file, options: options)
        return file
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
