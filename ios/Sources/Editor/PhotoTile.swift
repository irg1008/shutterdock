import SwiftUI

/// A look or an effect, shown on the photo itself.
struct PhotoTile: View {
    let name: String
    var symbol = "photo"
    var sample: CGImage?
    var isOn = false
    var isFavorite = false

    var body: some View {
        VStack(spacing: 5) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let sample {
                        Image(decorative: sample, scale: 1).resizable().scaledToFill()
                    } else {
                        Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
                    }
                }
                .background(.fill.tertiary)
                .clipShape(.rect(cornerRadius: 14))
                .overlay { if isOn { RoundedRectangle(cornerRadius: 14).strokeBorder(.tint, lineWidth: 3) } }
                .overlay(alignment: .topTrailing) {
                    if isFavorite { Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.white).shadow(radius: 2).padding(6) }
                }
            Text(name.translated).font(.caption.weight(isOn ? .semibold : .regular)).lineLimit(1)
        }
        // Without this, the hidden sides of a wide photo take taps meant for the next one.
        .contentShape([.interaction, .accessibility, .contextMenuPreview], .rect(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// A group of tiles under its name.
struct TileSection<Tiles: View>: View {
    let title: String
    @ViewBuilder let tiles: Tiles

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.translated).font(.headline).padding(.horizontal).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)], spacing: 12) { tiles }.padding(.horizontal)
        }
    }
}

struct FavoriteButton: View {
    let isFavorite: Bool
    let toggle: () -> Void
    /// Only in the row, since the full list has its own button for it.
    var reorder: (() -> Void)?

    var body: some View {
        if let reorder, isFavorite { Button("Reorder favorites", systemImage: "arrow.left.arrow.right", action: reorder) }
        Button(isFavorite ? "Remove from favorites" : "Add to favorites", systemImage: isFavorite ? "heart.slash" : "heart") {
            withAnimation(.snappy) { toggle() }
        }
    }
}

/// Drag the favorites into the order they have in the row.
struct FavoritesOrder<Item: Identifiable>: View {
    @Binding var items: [Item]
    let name: (Item) -> String
    let sample: (Item) -> CGImage?

    var body: some View {
        List {
            ForEach(items) { item in
                HStack(spacing: 12) {
                    if let sample = sample(item) {
                        Image(decorative: sample, scale: 1).resizable().scaledToFill().frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 8))
                    }
                    Text(name(item).translated)
                }
            }
            .onMove { items.move(fromOffsets: $0, toOffset: $1) }
            .onDelete { items.remove(atOffsets: $0) }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Your favorites")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The same list, opened from the row.
struct FavoritesOrderSheet<Item: Identifiable>: View {
    @Binding var items: [Item]
    let name: (Item) -> String
    let sample: (Item) -> CGImage?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            FavoritesOrder(items: $items, name: name, sample: sample)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", role: .confirm) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
