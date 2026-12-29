import SwiftUI

/// A look or an effect, shown on the photo itself.
struct PhotoTile: View {
    let name: String
    var symbol = "photo"
    var sample: CGImage?
    var isOn = false
    var isFavorite = false
    /// Needs Pro, which this person doesn't have.
    var isPro = false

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
                .overlay(alignment: .bottomLeading) { if isPro { ProLabel().padding(5) } }
            Text(name.translated).font(.caption.weight(isOn ? .semibold : .regular)).lineLimit(1)
        }
        // Without this, the hidden sides of a wide photo take taps meant for the next one.
        .contentShape([.interaction, .accessibility, .contextMenuPreview, .dragPreview], .rect(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityValue(isPro ? Text("Needs Pro") : Text(verbatim: ""))
    }
}

struct ProLabel: View {
    var body: some View {
        Text(verbatim: "Pro").font(.caption2.bold()).foregroundStyle(.black)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.orange, in: .capsule)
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

    var body: some View {
        Button(isFavorite ? "Remove from favorites" : "Add to favorites", systemImage: isFavorite ? "heart.slash" : "heart") {
            withAnimation(.snappy) { toggle() }
        }
    }
}

/// Hold a favorite and drag it to its new place, as with the apps on the Home Screen. Holding it still opens its menu.
struct FavoriteDrag<Item: Identifiable>: ViewModifier {
    let item: Item
    let name: String
    @Binding var items: [Item]
    @Binding var dragged: Item.ID?

    private var index: Int? { items.firstIndex { $0.id == item.id } }

    @ViewBuilder func body(content: Content) -> some View {
        if let index {
            content
                .onDrag {
                    dragged = item.id
                    return NSItemProvider(object: name as NSString)
                }
                .onDrop(of: [.text], delegate: FavoriteDrop(item: item.id, items: $items, dragged: $dragged))
                // VoiceOver has no dragging.
                .accessibilityActions {
                    if index > 0 { Button("Move left") { move(to: index - 1) } }
                    if index < items.count - 1 { Button("Move right") { move(to: index + 1) } }
                }
        } else {
            content
        }
    }

    private func move(to place: Int) {
        guard let index else { return }
        withAnimation(.snappy) { items.move(fromOffsets: [index], toOffset: place > index ? place + 1 : place) }
    }
}

/// The others make room while the finger is still down.
private struct FavoriteDrop<Item: Identifiable>: DropDelegate {
    let item: Item.ID
    @Binding var items: [Item]
    @Binding var dragged: Item.ID?

    func validateDrop(info: DropInfo) -> Bool { dragged != nil }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func dropEntered(info: DropInfo) {
        guard let dragged, dragged != item, let start = items.firstIndex(where: { $0.id == dragged }),
              let end = items.firstIndex(where: { $0.id == item })
        else { return }
        withAnimation(.snappy) { items.move(fromOffsets: [start], toOffset: end > start ? end + 1 : end) }
    }

    func performDrop(info: DropInfo) -> Bool {
        dragged = nil
        return true
    }
}
