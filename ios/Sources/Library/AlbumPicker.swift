import Photos
import SwiftUI

/// Large covers to choose an album from, or to make a new one with these photos.
struct AlbumPicker: View {
    let count: Int
    /// The album that is open, which already has them.
    let current: String
    let picked: (Choice) -> Void
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var isNaming = false
    @State private var name = ""

    enum Choice { case album(String), new(String) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 18) {
                    Button { isNaming = true } label: {
                        cell(String(localized: "New album"), count == 1 ? String(localized: "With this one") : String(localized: "With these \(count)")) { Image(systemName: "plus").font(.title) }
                    }
                    .accessibilityIdentifier("New album with these")
                    ForEach(library.albums.filter { $0.id != current }) { album in
                        Button { pick(.album(album.id)) } label: {
                            cell(album.title, countText(album.count, videos: album.videos)) { AlbumCover(album: album.id) }
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding()
            }
            .navigationTitle("Add to album")
            .navigationSubtitle(countText(count, videos: 0))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .alert("New album", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) { name = "" }
            Button("Create") {
                let title = name.trimmingCharacters(in: .whitespaces)
                name = ""
                if !title.isEmpty { pick(.new(title)) }
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    private func pick(_ choice: Choice) {
        picked(choice)
        dismiss()
    }

    private func cell(_ title: String, _ text: String, @ViewBuilder cover: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Rectangle().fill(.fill.tertiary)
                .overlay { cover() }
                .frame(height: 116)
                .clipShape(.rect(cornerRadius: 20))
                .padding(.bottom, 6)
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct AlbumCover: View {
    let album: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: "photo").foregroundStyle(.secondary) }
        }
        .task {
            guard let first = PhotoLibrary.assets(in: album).first else { return }
            for await next in PhotoLibrary.images(for: first, size: CGSize(width: 600, height: 400), fill: true) { image = next }
        }
    }
}
