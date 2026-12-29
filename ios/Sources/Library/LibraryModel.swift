import Photos
import SwiftUI

enum AppTab { case cameras, library }

@MainActor @Observable
final class LibraryModel {
    var tab = AppTab.cameras
    private(set) var albums: [AlbumInfo] = []
    private(set) var downloads: AlbumInfo?
    private(set) var cameras: [OwnedCamera] = []
    private(set) var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    /// Goes up when Photos changes, so that screens read their photos again.
    private(set) var version = 0
    var problem: String?
    /// A photo that was just added, for the Library to open.
    var opens: String?
    @ObservationIgnored private var observer: ChangeObserver?
    @ObservationIgnored private var cameraSearch: Task<Void, Never>?

    func start() async {
        if access == .notDetermined { _ = await PhotoLibrary.requestAccess() }
        reload()
        if observer == nil, access == .authorized {
            observer = ChangeObserver { [weak self] in
                Task { @MainActor in self?.reload() }
            }
        }
    }

    func reload() {
        access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard access == .authorized else { return }
        let all = PhotoLibrary.albums()
        downloads = all.first { $0.title == PhotoLibrary.downloadsTitle }
        albums = all.filter { $0.title != PhotoLibrary.downloadsTitle }
        version += 1
        cameraSearch?.cancel()
        cameraSearch = Task { [downloads] in
            var found: [OwnedCamera] = []
            if let downloads { found = await PhotoLibrary.ownedCameras(in: downloads.id) }
            if !Task.isCancelled { cameras = found }
        }
    }

    /// Opens the newest of the photos that were just added. Swiping leads to the others.
    func show(_ added: [String]) {
        guard let newest = PhotoLibrary.newest(of: added) else { return }
        opens = newest
        tab = .library
        reload()
    }

    func change(_ work: @escaping @Sendable () async throws -> Void) {
        Task {
            do { try await work() } catch { problem = error.localizedDescription }
            reload()
        }
    }
}

nonisolated private final class ChangeObserver: NSObject, PHPhotoLibraryChangeObserver {
    private let changed: @Sendable () -> Void

    init(_ changed: @escaping @Sendable () -> Void) {
        self.changed = changed
        super.init()
        PHPhotoLibrary.shared().register(self)
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) { changed() }
}
