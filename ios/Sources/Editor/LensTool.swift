import EditKit
import SwiftUI

/// The layers of light and lens effects, and the controls of the chosen one.
struct LensTool: View {
    let model: EditorModel
    @Binding var picked: UUID?
    let chosen: LensLayer?
    @State private var control = LensLayer.Control.strength
    @State private var isAdding = false

    private var layers: [LensLayer] { model.edit.lens.layers }
    private var isFull: Bool { layers.count >= Lens.mostLayers }

    /// Not every effect has every control.
    private func shownControl(_ layer: LensLayer) -> LensLayer.Control { layer.kind.controls.contains(control) ? control : .strength }

    var body: some View {
        VStack(spacing: 8) {
            if let chosen {
                row
                controls(of: chosen)
                setting(of: chosen)
            } else {
                Button { isAdding = true } label: {
                    Label("Add an effect", systemImage: "plus").font(.headline).padding(.horizontal, 8)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                Text("Sun rays, flares, streaks, fog, bokeh and more. Put several on top of each other.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 40)
            }
        }
        .sheet(isPresented: $isAdding) { LensPicker(model: model, picked: add) }
        .sensoryFeedback(.selection, trigger: picked)
    }

    private var row: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    Button { isAdding = true } label: { chip("Add", "plus", isOn: false) }
                        .disabled(isFull)
                        .opacity(isFull ? 0.4 : 1)
                        .accessibilityLabel("Add an effect")
                    ForEach(layers) { layer in
                        let isOn = layer.id == chosen?.id
                        Button { picked = layer.id } label: {
                            chip(layer.kind.name, layer.kind.symbol, isOn: isOn, tint: layer.tint).opacity(layer.isOn ? 1 : 0.4)
                        }
                        .simultaneousGesture(TapGesture(count: 2).onEnded { change(layer) { $0.isHidden.toggle() } })
                        .contextMenu { options(for: layer) }
                        .accessibilityLabel("\(layer.kind.name) layer")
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
            Text(name).font(.caption2).lineLimit(1)
        }
        .frame(width: 66)
        .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .contentShape(.rect)
    }

    private func controls(of layer: LensLayer) -> some View {
        HStack(spacing: 2) {
            ForEach(layer.kind.controls) { item in
                let isOn = item == shownControl(layer)
                Button { withAnimation(.snappy) { control = item } } label: {
                    Text(item.rawValue)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .foregroundStyle(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .background { if isOn { Capsule().fill(.fill.secondary) } }
                        .contentShape(.capsule)
                }
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Menu { options(for: layer) } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: 40, height: 30).contentShape(.rect)
            }
            .accessibilityLabel("Layer options")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }

    @ViewBuilder private func setting(of layer: LensLayer) -> some View {
        let control = shownControl(layer)
        if control == .color {
            colors(of: layer)
        } else {
            LabeledSlider(
                model: model, name: control.rawValue, path: \.lens[layer.id, control], range: control == .turn ? -90...90 : 0...1,
                unit: control == .turn ? "°" : "", usual: control.usual, canPause: control == .strength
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
        .accessibilityLabel(name)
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

    private func change(_ layer: LensLayer, _ work: (inout LensLayer) -> Void) {
        guard let index = layers.firstIndex(where: { $0.id == layer.id }) else { return }
        var edit = model.edit
        work(&edit.lens.layers[index])
        model.edit = edit
        picked = layer.id
    }

    private func add(_ kind: LensLayer.Kind) {
        var layer = LensLayer(kind)
        // A second one of a kind has its parts elsewhere.
        layer.seed += layers.count { $0.kind == kind }
        insert(layer)
    }

    private func insert(_ layer: LensLayer) {
        guard !isFull else { return }
        withAnimation(.snappy) { model.edit.lens.layers.append(layer) }
        control = .strength
        picked = layer.id
    }
}

/// Every effect, shown on the photo itself.
private struct LensPicker: View {
    let model: EditorModel
    let picked: (LensLayer.Kind) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(LensLayer.Group.allCases) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.rawValue).font(.headline).padding(.horizontal).accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 12) {
                                ForEach(group.kinds) { kind in tile(kind) }
                            }
                            .padding(.horizontal)
                        }
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle("Add an effect")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", role: .close) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task { await model.loadLensSamples() }
    }

    private func tile(_ kind: LensLayer.Kind) -> some View {
        Button {
            picked(kind)
            dismiss()
        } label: {
            VStack(spacing: 6) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if let sample = model.lensSamples[kind] {
                            Image(decorative: sample, scale: 1).resizable().scaledToFill()
                        } else {
                            Image(systemName: kind.symbol).font(.title2).foregroundStyle(.secondary)
                        }
                    }
                    .background(.fill.tertiary)
                    .clipShape(.rect(cornerRadius: 14))
                Text(kind.name).font(.caption).lineLimit(1)
            }
            // Without this, the hidden sides of a wide photo take taps meant for the next one.
            .contentShape([.interaction, .accessibility], .rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Add \(kind.name)")
            .accessibilityAddTraits(.isButton)
        }
        .buttonStyle(.plain)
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
