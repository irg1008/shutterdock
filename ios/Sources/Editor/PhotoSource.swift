import CameraKit
import CoreImage
import EditKit
import Photos
import os

/// A photo opened for editing. Photos keeps the original, so every edit can be undone later.
nonisolated struct PhotoSource: @unchecked Sendable {
    /// From before the app got its own ID. It stays, so that photos edited back then can still be changed.
    private static let format = "io.github.irg1008.wificam.edit"
    private static let version = "1"
    private static let log = Logger(subsystem: "com.shutterdock.app", category: "editor")

    let asset: PHAsset
    private let input: PHContentEditingInput
    /// What was changed the last time, if this app did it.
    let edit: PhotoEdit?
    /// Whether anything can be undone, whichever app changed it.
    let isChanged: Bool

    static func open(_ asset: PHAsset) async -> PhotoSource? {
        // The list can still hold the photo as it was before its last edit.
        let asset = PHAsset.fetchAssets(withLocalIdentifiers: [asset.localIdentifier], options: nil).firstObject ?? asset
        let options = PHContentEditingInputRequestOptions()
        options.isNetworkAccessAllowed = true
        options.canHandleAdjustmentData = { $0.formatIdentifier == format && $0.formatVersion == version }
        return await withCheckedContinuation { continuation in
            asset.requestContentEditingInput(with: options) { input, _ in
                continuation.resume(returning: input.map { PhotoSource(asset: asset, input: $0) })
            }
        }
    }

    private init(asset: PHAsset, input: PHContentEditingInput) {
        func read(_ data: Data) -> PhotoEdit? {
            guard var edit = try? JSONDecoder().decode(PhotoEdit.self, from: data) else { return nil }
            if edit.needsAnchor, let photo = input.fullSizeImageURL.flatMap({ PhotoFile.open($0, longestSide: nil) }) {
                edit.anchorLights(in: photo.extent.size)
            }
            return edit
        }
        self.asset = asset
        self.input = input
        let saved = input.adjustmentData
        isChanged = asset.hasAdjustments
        edit = saved.flatMap {
            $0.formatIdentifier == Self.format ? read($0.data) : nil
        }
    }

    func image(longestSide: Double? = nil) -> CIImage? {
        input.fullSizeImageURL.flatMap { PhotoFile.open($0, longestSide: longestSide) }
    }

    /// A finished edit that Photos doesn't have yet.
    struct Change: @unchecked Sendable {
        let asset: PHAsset
        let edit: PhotoEdit
        /// Nil to go back to the original.
        fileprivate let output: PHContentEditingOutput?
    }

    /// Changes the photo itself.
    func save(_ edit: PhotoEdit, grade: Grade, with context: CIContext) async throws {
        try await Self.apply([change(edit, grade: grade, with: context)])
    }

    /// Draws the photo with its edit, for `apply`.
    func change(_ edit: PhotoEdit, grade: Grade, with context: CIContext) throws -> Change {
        if edit == PhotoEdit(), isChanged { return Change(asset: asset, edit: edit, output: nil) }
        guard let original = image() else { throw CocoaError(.fileReadCorruptFile) }
        return try change(edit) { try PhotoFile.write(edit.apply(to: original, grade: grade), like: original, to: $0, with: context) }
    }

    private func change(_ edit: PhotoEdit, picture: (URL) throws -> Void) throws -> Change {
        let output = PHContentEditingOutput(contentEditingInput: input)
        output.adjustmentData = PHAdjustmentData(
            formatIdentifier: Self.format, formatVersion: Self.version, data: try JSONEncoder().encode(edit)
        )
        try picture(output.renderedContentURL(for: .jpeg))
        return Change(asset: asset, edit: edit, output: output)
    }

    /// All in one step, so that Photos asks only once.
    static func apply(_ changes: [Change]) async throws {
        guard !changes.isEmpty else { return }
        try await PHPhotoLibrary.shared().performChanges {
            for change in changes {
                let request = PHAssetChangeRequest(for: change.asset)
                if let output = change.output { request.contentEditingOutput = output } else { request.revertAssetContentToOriginal() }
            }
        }
    }

    /// Leaves the photo alone and adds a second one with the edit on it. Returns the new one's id.
    func saveCopy(_ edit: PhotoEdit, grade: Grade, with context: CIContext) async throws -> String {
        guard let file = input.fullSizeImageURL, let original = image() else { throw CocoaError(.fileReadCorruptFile) }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let name = PhotoLibrary.names(of: asset).first.map { ($0 as NSString).deletingPathExtension } ?? "Photo"
        let copy = folder.appending(path: "\(name)-edited").appendingPathExtension(file.pathExtension)
        try FileManager.default.copyItem(at: file, to: copy)
        let picture = folder.appending(path: "picture.jpg")
        if edit != PhotoEdit() { try PhotoFile.write(edit.apply(to: original, grade: grade), like: original, to: picture, with: context) }
        Self.log.notice("copy: drawn")
        let id = asset.localIdentifier
        let camera = await PhotoLibrary.cameras(of: [id])[id] ?? "Other cameras"
        let new = try await PhotoLibrary.save([copy], from: camera, taken: asset.creationDate)
        Self.log.notice("copy: added")
        guard edit != PhotoEdit() else { return new }
        // In a second step. A photo added together with its edit shows the edit in the grid, but not when it's opened.
        guard let added = PHAsset.fetchAssets(withLocalIdentifiers: [new], options: nil).firstObject,
            let source = await Self.open(added)
        else { throw CocoaError(.fileReadUnknown) }
        Self.log.notice("copy: opened")
        try await Self.apply([source.change(edit) { try FileManager.default.copyItem(at: picture, to: $0) }])
        Self.log.notice("copy: edited")
        return new
    }

    func revert() async throws {
        let asset = asset
        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: asset).revertAssetContentToOriginal() }
    }}
