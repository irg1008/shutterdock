import Foundation
import Photos

/// How photos leave the app.
nonisolated struct ShareStyle: Hashable, Sendable {
    enum Size: String, CaseIterable, Sendable {
        case full = "Full", medium = "Medium", small = "Small"

        /// How wide the photo gets, in pixels. Nil keeps it as it is.
        var width: Double? {
            switch self {
            case .full: nil
            case .medium: 2048
            // What Instagram and TikTok show.
            case .small: 1080
            }
        }
    }

    var size = Size.full
    var includesLocation = false

    func pixels(of asset: PHAsset) -> CGSize {
        let whole = CGSize(width: asset.pixelWidth, height: asset.pixelHeight)
        guard let width = size.width, whole.width > width else { return whole }
        return CGSize(width: width, height: (whole.height * width / whole.width).rounded())
    }

    /// Files ready to share. Videos stay as they are, with the place if the camera saved it.
    @MainActor
    func files(for assets: [PHAsset], in folder: URL, progress: (Int) -> Void = { _ in }) async throws -> [URL] {
        var files: [URL] = []
        for (index, asset) in assets.enumerated() {
            try Task.checkCancellation()
            progress(index + 1)
            let name = PhotoLibrary.names(of: asset).first ?? "Photo"
            // Two photos can have the same name.
            let place = folder.appending(path: "\(index + 1)")
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            if asset.mediaType == .video {
                files.append(try await PhotoLibrary.export(asset, to: place.appending(path: name)))
                continue
            }
            let file = place.appending(path: (name as NSString).deletingPathExtension + ".jpg")
            let pixels = pixels(of: asset)
            try await PhotoLibrary.writeJPEG(
                asset, to: file, longestSide: size == .full ? nil : max(pixels.width, pixels.height), keepsPlace: includesLocation
            )
            files.append(file)
        }
        return files
    }
}
