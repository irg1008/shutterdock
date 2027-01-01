import EditKit
import SwiftUI

/// The layers of light and lens effects, and the controls of the chosen one.
struct LensTool: View {
    let model: EditorModel
    @Binding var picked: UUID?
    /// Nothing is chosen, although there are layers.
    @Binding var isFree: Bool
    @Binding var control: LensLayer.Control
    let chosen: LensLayer?
    /// Shows every slider and the effects to add, for a wide display.
    var isPanel = false
    @State private var isAdding = false
    @State private var pickedAt = Date.distantPast
    @State private var dragged: LensLayer.Kind.ID?
    @AppStorage("lensFavorites") private var favorites = LensFavorites()

    private var layers: [LensLayer] { model.edit.lens.layers }
    private var isFull: Bool { layers.count >= Lens.mostLayers }

    /// Not every effect has every control.
    private func shownControl(_ layer: LensLayer) -> LensLayer.Control { layer.kind.controls.contains(control) ? control : .strength }

    var body: some View {
        Group { if isPanel { panel } else { tool } }
            .sheet(isPresented: $isAdding) { LensPicker(model: model, picked: add) }
            .sensoryFeedback(.selection, trigger: chosen?.id)
            .sensoryFeedback(.selection, trigger: favorites)
    }

    private var panel: some View {
        VStack(spacing: 8) {
            if !layers.isEmpty { row }
            if let chosen {
                HStack {
                    Text(chosen.kind.name.translated).font(.headline)
                    Spacer()
                    menu(of: chosen)
                }
                .padding(.horizontal)
                ForEach(chosen.kind.controls) { setting($0, of: chosen) }
            }
            LensPicker(model: model, isPanel: true, picked: add)
        }
    }

    private var tool: some View {
        VStack(spacing: 8) {
            // One row for both cases. A new one after the first tap would lose the second tap of a double tap.
            if !layers.isEmpty { row }
            if let chosen {
                controls(of: chosen)
                setting(shownControl(chosen), of: chosen)
            } else if !layers.isEmpty {
                Text("Your fingers move the photo now. Tap an effect to change it.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    // As high as the controls, so that the photo stays where it is.
                    .frame(maxWidth: .infinity).frame(height: 70).padding(.horizontal)
            } else {
                starters
                Text(favorites.kinds.isEmpty ? "Hold an effect in the list to keep it here" : "Hold an effect to move or remove it")
                    .font(.footnote).foregroundStyle(.secondary).frame(height: 32)
            }
        }
    }

    /// All effects behind the first button, and then the favorites, in the same way as the looks.
    private var starters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                Button { isAdding = true } label: { PhotoTile(name: "All effects", symbol: "plus", sample: nil).frame(width: 72) }
                    .accessibilityLabel("Add an effect")
                ForEach(favorites.kinds) { kind in
                    Button { add(kind) } label: {
                        PhotoTile(name: kind.name, symbol: kind.symbol, sample: model.lensSamples[kind]).frame(width: 72)
                    }
                    .contextMenu { FavoriteButton(isFavorite: true) { favorites.toggle(kind) } }
                    .modifier(FavoriteDrag(item: kind, name: kind.name.translated, items: $favorites.kinds, dragged: $dragged))
                    .accessibilityLabel("Favorite \(kind.name.translated)")
                }
            }
            .padding(.horizontal)
            .buttonStyle(.plain)
        }
        .scrollIndicators(.hidden)
        .task(id: model.phase) { await model.loadLensSamples(first: favorites.kinds) }
    }

    private var row: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    // A panel has them all below.
                    if !isPanel {
                        Button { isAdding = true } label: { chip("Add", "plus", isOn: false) }
                            .disabled(isFull)
                            .opacity(isFull ? 0.4 : 1)
                            .accessibilityLabel("Add an effect")
                    }
                    ForEach(layers) { layer in
                        let isOn = layer.id == chosen?.id
                        Button { tap(layer) } label: {
                            chip(layer.kind.name, layer.kind.symbol, isOn: isOn, tint: layer.tint).opacity(layer.isOn ? 1 : 0.4)
                        }
                        .simultaneousGesture(TapGesture(count: 2).onEnded { change(layer) { $0.isHidden.toggle() } })
                        // Room around it, or the rounded corners of the preview cut off some of the circle.
                        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 18).inset(by: -8))
                        .contextMenu { options(for: layer) }
                        .accessibilityLabel("\(layer.kind.name.translated) layer")
                        .accessibilityValue(layer.isOn ? "" : "Hidden")
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                        .id(layer.id)
                    }
                }
                .padding(.horizontal, 10)
                .buttonStyle(.plain)
            }
            .scrollIndicators(.hidden)
            .onChange(of: picked) { withAnimation { scroll.scrollTo(picked, anchor: .center) } }
        }
        .frame(height: 62)
    }

    private func chip(_ name: String, _ symbol: String, isOn: Bool, tint: [Double]? = nil) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.body)
                .frame(width: 42, height: 42)
                .background(isOn ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.fill.tertiary), in: .circle)
                .overlay(alignment: .topTrailing) {
                    if let tint { Circle().fill(Color(light: tint)).frame(width: 10, height: 10) }
                }
            Text(name.translated).font(.caption2).lineLimit(1)
        }
        .frame(width: 66)
        .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .contentShape(.rect)
    }

    private func controls(of layer: LensLayer) -> some View {
        HStack(spacing: 2) {
            ForEach(layer.kind.controls) { item in
                ChoiceButton(name: item.rawValue, isOn: item == shownControl(layer)) { control = item }
            }
            Spacer(minLength: 0)
            menu(of: layer)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }

    private func menu(of layer: LensLayer) -> some View {
        Menu { options(for: layer) } label: {
            Image(systemName: "ellipsis.circle").font(.title3).frame(width: 40, height: 30).contentShape(.rect)
        }
        .accessibilityLabel("Layer options")
    }

    @ViewBuilder private func setting(_ control: LensLayer.Control, of layer: LensLayer) -> some View {
        if control == .color {
            colors(of: layer)
        } else {
            LabeledSlider(
                model: model, name: control.rawValue, path: \.lens[layer.id, control], range: control == .turn ? -180...180 : 0...1,
                unit: control == .turn ? "°" : "", usual: control.usual, canPause: control == .strength, showsName: isPanel
            )
            // Each slider remembers how it was touched.
            .id("\(layer.id) \(control.rawValue)")
        }
    }

    private func colors(of layer: LensLayer) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                swatch("Its own colors", isOn: layer.tint == nil) {
                    Circle().fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                } pick: { change(layer) { $0.tint = nil } }
                ForEach(Self.tints, id: \.name) { item in
                    swatch(item.name, isOn: layer.tint == item.color) {
                        Circle().fill(Color(light: item.color))
                    } pick: { change(layer) { $0.tint = item.color } }
                }
                ColorPicker("Any color", selection: Binding { Color(light: layer.tint ?? [1, 1, 1]) } set: { color in
                    let parts = color.resolve(in: EnvironmentValues())
                    change(layer) { $0.tint = [parts.red, parts.green, parts.blue].map { min(1, max(0, Double($0))) } }
                }, supportsOpacity: false)
                .labelsHidden()
            }
            .padding(.horizontal)
            .frame(height: 32)
        }
        .scrollIndicators(.hidden)
    }

    private static let tints: [(name: String, color: [Double])] = [
        ("White", [1, 1, 1]), ("Gold", [1, 0.78, 0.36]), ("Orange", [1, 0.5, 0.15]), ("Red", [1, 0.22, 0.2]), ("Pink", [1, 0.4, 0.7]),
        ("Violet", [0.62, 0.4, 1]), ("Blue", [0.25, 0.5, 1]), ("Teal", [0.2, 0.9, 0.85]), ("Green", [0.45, 1, 0.45]),
    ]

    private func swatch(_ name: String, isOn: Bool, @ViewBuilder fill: () -> some View, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            fill()
                .frame(width: 24, height: 24)
                .padding(3)
                .overlay { Circle().strokeBorder(.white, lineWidth: isOn ? 2 : 0) }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name.translated)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private func options(for layer: LensLayer) -> some View {
        Button(layer.isHidden ? "Show" : "Hide", systemImage: layer.isHidden ? "eye" : "eye.slash") { change(layer) { $0.isHidden.toggle() } }
        if layer.kind.canShuffle {
            Button("Shuffle", systemImage: "shuffle") { change(layer) { $0.seed += 1 } }
        }
        Button("Duplicate", systemImage: "plus.square.on.square") { insert(layer.copy()) }.disabled(isFull)
        Button("Delete layer", systemImage: "trash", role: .destructive) {
            withAnimation(.snappy) { model.edit.lens.layers.removeAll { $0.id == layer.id } }
            if picked == layer.id { picked = nil }
        }
    }

    /// A tap on the chosen effect lets go of it. The second tap of a double tap, which hides it, doesn't.
    private func tap(_ layer: LensLayer) {
        if layer.id == chosen?.id, Date.now.timeIntervalSince(pickedAt) > 0.4 { isFree = true } else { pick(layer.id) }
    }

    private func pick(_ id: UUID) {
        (picked, isFree, pickedAt) = (id, false, .now)
    }

    private func change(_ layer: LensLayer, _ work: (inout LensLayer) -> Void) {
        guard let index = layers.firstIndex(where: { $0.id == layer.id }) else { return }
        var edit = model.edit
        work(&edit.lens.layers[index])
        model.edit = edit
        pick(layer.id)
    }

    private func add(_ kind: LensLayer.Kind) {
        var layer = LensLayer(kind)
        // A second one of a kind has its parts elsewhere.
        layer.seed += layers.count { $0.kind == kind }
        insert(model.edit.crop.placed(layer, in: model.turnedSize))
    }

    private func insert(_ layer: LensLayer) {
        guard !isFull else { return }
        withAnimation(.snappy) { model.edit.lens.layers.append(layer) }
        control = .strength
        pick(layer.id)
    }
}

/// Every effect, shown on the photo itself.
private struct LensPicker: View {
    let model: EditorModel
    var isPanel = false
    let picked: (LensLayer.Kind) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lensFavorites") private var favorites = LensFavorites()
    @State private var dragged: LensLayer.Kind.ID?
    @State private var search = ""

    /// A group's name finds all of its effects.
    private var found: [LensLayer.Kind] {
        LensLayer.Group.allCases.flatMap { group in
            group.kinds.filter { kind in [kind.name, group.rawValue].contains { $0.translated.localizedStandardContains(search) } }
        }
    }

    var body: some View {
        Group {
            if isPanel {
                list
            } else {
                NavigationStack {
                    list
                        // At the top: on iOS 27, with the field floating at the bottom, the list takes no taps once the sheet has grown.
                        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search effects")
                        .navigationTitle("Add an effect")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Close", role: .close) { dismiss() } }
                        }
                }
                .presentationDetents([.medium, .large])
            }
        }
        .task(id: model.phase) { await model.loadLensSamples() }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if search.isEmpty {
                    if !favorites.kinds.isEmpty {
                        TileSection(title: "Favorites") {
                            ForEach(favorites.kinds) { kind in
                                tile(kind, inFavorites: true)
                                    .modifier(FavoriteDrag(item: kind, name: kind.name.translated, items: $favorites.kinds, dragged: $dragged))
                            }
                        }
                    }
                    ForEach(LensLayer.Group.allCases) { group in
                        TileSection(title: group.rawValue) { ForEach(group.kinds) { kind in tile(kind) } }
                    }
                } else if found.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else {
                    TileSection(title: "Effects") { ForEach(found) { kind in tile(kind) } }
                }
            }
            .padding(.vertical)
        }
    }

    private func tile(_ kind: LensLayer.Kind, inFavorites: Bool = false) -> some View {
        Button {
            picked(kind)
            // A panel stays, and closing it here would close the editor.
            if !isPanel { dismiss() }
        } label: {
            PhotoTile(name: kind.name, symbol: kind.symbol, sample: model.lensSamples[kind], isFavorite: favorites.kinds.contains(kind))
        }
        .buttonStyle(.plain)
        .contextMenu { FavoriteButton(isFavorite: favorites.kinds.contains(kind)) { favorites.toggle(kind) } }
        .accessibilityLabel(inFavorites ? "Favorite \(kind.name.translated)" : "Add \(kind.name.translated)")
    }
}

/// Starts with the best known effects, until the first change.
private struct LensFavorites: RawRepresentable, Equatable {
    var kinds: [LensLayer.Kind] = [.rays, .flare, .swirl, .shafts, .cinema, .bokeh, .fog]

    init() {}
    init?(rawValue: String) { kinds = rawValue.split(separator: ",").compactMap { LensLayer.Kind(rawValue: String($0)) } }
    var rawValue: String { kinds.map(\.rawValue).joined(separator: ",") }

    mutating func toggle(_ kind: LensLayer.Kind) {
        if let index = kinds.firstIndex(of: kind) { kinds.remove(at: index) } else { kinds.append(kind) }
    }
}

private extension LensLayer.Control {
    /// What a new layer starts with.
    var usual: Double {
        switch self {
        case .strength: 0.6
        case .size: 0.5
        case .turn, .softness, .color: 0
        }
    }
}

private extension LensLayer.Kind {
    var symbol: String {
        switch self {
        case .rays: "sun.max"
        case .beams: "rays"
        case .shafts: "window.vertical.open"
        case .sunstar: "sparkle"
        case .flare: "sun.min"
        case .cinema: "film"
        case .halo: "circle.circle"
        case .glow: "sun.max.fill"
        case .ghosts: "circle.hexagongrid"
        case .prism: "rainbow"
        case .streaks: "line.3.horizontal"
        case .lines: "wind"
        case .cross: "sparkles"
        case .fog: "cloud.fog"
        case .bokeh: "circle.grid.2x2"
        case .snow: "snowflake"
        case .rain: "cloud.rain"
        case .dust: "aqi.medium"
        case .swirl: "tornado"
        case .softEdges: "circle.dashed"
        case .fringe: "circle.grid.cross"
        }
    }
}

private extension Color {
    init(light: [Double]) { self.init(red: light[0], green: light[1], blue: light[2]) }
}
