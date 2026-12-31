import OSLog
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// Photos under the finger, on their way to an album or to another app.
struct DraggedPhotos {
    let id = UUID()
    let photos: [String]
    /// A long press picks photos up too, before it's clear that they will move.
    var isMoving = false
    /// iOS can ask for the same drag more than once, and lets go of the spare ones while the photo still moves.
    fileprivate var holders = 1
    /// The album under the finger.
    fileprivate var target: Target?

    fileprivate struct Target {
        let id: UUID
        let take: @MainActor ([String]) -> Void
    }
}

/// What the app hands to iOS for a drag. iOS lets go of it when the drag is over, which nothing else tells on iOS 26.
nonisolated private final class DragProvider: NSItemProvider, @unchecked Sendable {
    private let ended: @Sendable () -> Void

    init(ended: @escaping @Sendable () -> Void) {
        self.ended = ended
        super.init()
    }

    deinit { ended() }
}

extension LibraryModel {
    /// Other apps get the photo that was held. The albums here get all of them.
    func drag(_ photos: [String], holding asset: PHAsset) -> NSItemProvider {
        if dragged?.photos == photos { dragged?.holders += 1 } else { dragged = DraggedPhotos(photos: photos) }
        let provider = DragProvider { [weak self, id = dragged?.id] in
            Task { @MainActor [weak self] in
                // A photo that was just let go can still be on its way into an album.
                try? await Task.sleep(for: .seconds(0.5))
                guard let self, self.dragged?.id == id else { return }
                self.dragged?.holders -= 1
                if self.dragged?.holders == 0 {
                    // Not after a long press that only opened a menu, since that would take the menu away.
                    if self.dragged?.isMoving == true { self.drags += 1 }
                    self.dragged = nil
                }
            }
        }
        PhotoLibrary.provide(asset, through: provider)
        return provider
    }
}

private extension LibraryModel {
    func drop() -> Bool {
        guard let dragged else { return false }
        self.dragged = nil
        drags += 1
        guard let target = dragged.target else { return false }
        target.take(dragged.photos)
        return true
    }
}

private let photoTypes: [UTType] = [.image, .movie]

extension View {
    /// Shows where photos can go once they move.
    func noticesDraggedPhotos() -> some View { modifier(DragWatch()) }

    /// An album that takes photos dropped on it.
    func takesPhotos(_ take: @escaping @MainActor ([String]) -> Void) -> some View { modifier(PhotoTarget(take: take)) }
}

private struct DragWatch: ViewModifier {
    @Environment(LibraryModel.self) private var library

    func body(content: Content) -> some View { content.onDrop(of: photoTypes, delegate: Watcher(library: library)) }

    private struct Watcher: DropDelegate {
        let library: LibraryModel

        func validateDrop(info: DropInfo) -> Bool { library.dragged != nil }
        func dropEntered(info: DropInfo) { library.dragged?.isMoving = true }
        // Between albums there is nothing to do, since the photos are here already. But iOS only tells that they were let go when they may be dropped,
        // and lets go of the drag itself much later. Over an album, it can still ask the list around it.
        func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: library.dragged?.target == nil ? .move : .copy) }
        func performDrop(info: DropInfo) -> Bool { library.drop() }
    }
}

private struct PhotoTarget: ViewModifier {
    let take: @MainActor ([String]) -> Void
    @Environment(LibraryModel.self) private var library
    @State private var id = UUID()

    func body(content: Content) -> some View {
        // From the drag itself, so that it can't stay large when that ends.
        let isOver = library.dragged?.target?.id == id
        content
            .scaleEffect(isOver ? 1.08 : 1)
            .animation(.snappy(duration: 0.2), value: isOver)
            .sensoryFeedback(.selection, trigger: isOver) { _, new in new }
            .onDrop(of: photoTypes, delegate: Target(library: library, id: id, take: take))
    }

    private struct Target: DropDelegate {
        let library: LibraryModel
        let id: UUID
        let take: @MainActor ([String]) -> Void

        func validateDrop(info: DropInfo) -> Bool { library.dragged != nil }
        func dropEntered(info: DropInfo) {
            library.dragged?.target = .init(id: id, take: take)
        }
        func dropExited(info: DropInfo) {
            if library.dragged?.target?.id == id { library.dragged?.target = nil }
        }
        func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }

        func performDrop(info: DropInfo) -> Bool {
            library.dragged?.target = .init(id: id, take: take)
            return library.drop()
        }
    }
}

/// The albums, near the finger while photos move.
struct AlbumShelf: View {
    @Environment(LibraryModel.self) private var library
    let current: String
    let create: @MainActor ([String]) -> Void
    let added: () -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            tile(String(localized: "New album")) { Image(systemName: "plus").font(.title2) }.takesPhotos(create)
            // As many as fit, since a list can't scroll during a drag.
            ForEach(library.albums.filter { $0.id != current }.prefix(11)) { album in
                tile(album.title) { AlbumCover(album: album.id) }.takesPhotos { photos in
                    library.add(photos, to: album)
                    added()
                }
            }
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
        .padding(.horizontal)
        .padding(.bottom, 6)
        .contentShape(.rect)
        // Letting go between two albums.
        .noticesDraggedPhotos()
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func tile(_ name: String, @ViewBuilder cover: () -> some View) -> some View {
        VStack(spacing: 4) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { cover() }
                .background(.fill.tertiary)
                .clipShape(.rect(cornerRadius: 14))
            Text(name).font(.caption).lineLimit(1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityIdentifier("Drop on \(name)")
    }
}

/// What is under the finger.
struct DragPreview: View {
    let asset: PHAsset
    let count: Int

    var body: some View {
        AssetTile(asset: asset, showsLength: false)
            .frame(width: 110, height: 110)
            .clipShape(.rect(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                if count > 1 {
                    Text(verbatim: "\(count)")
                        .font(.footnote.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 24)
                        .background(.orange, in: .capsule)
                        .padding(6)
                }
            }
    }
}

/// What just happened to photos, with a way back.
struct NoticeBar: View {
    @Environment(LibraryModel.self) private var library
    let notice: LibraryNotice

    #if DEBUG
    /// Longer in tests, so that it can't look swiped away when its time was only up.
    private static let seconds = ProcessInfo.processInfo.environment["NOTICE_SECONDS"].flatMap(Double.init) ?? 6
    #else
    private static let seconds = 6.0
    #endif

    var body: some View {
        HStack(spacing: 12) {
            Text(notice.text).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if notice.undo != nil { Button("Undo", action: library.undo).font(.subheadline.weight(.semibold)).buttonStyle(.glass) }
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .frame(minHeight: 56)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.horizontal)
        .padding(.bottom, 6)
        .modifier(SwipeAway { if library.notice?.id == notice.id { library.notice = nil } })
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: notice.id) {
            try? await Task.sleep(for: .seconds(Self.seconds))
            if !Task.isCancelled, library.notice?.id == notice.id { library.notice = nil }
        }
    }
}
