import EditKit
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// Looks, light and color, and cropping for one photo of the Library.
struct EditorScreen: View {
    let asset: PHAsset
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var model: EditorModel
    @State private var tool = Tool.looks
    @GestureState private var isHolding = false
    @State private var asksDiscard = false

    enum Tool: String, CaseIterable {
        case looks = "Looks", adjust = "Adjust", effects = "Effects", crop = "Crop", frame = "Frame"

        var symbol: String {
            switch self {
            case .looks: "camera.filters"
            case .adjust: "dial.low"
            case .effects: "sparkles"
            case .crop: "crop.rotate"
            case .frame: "photo.artframe"
            }
        }
    }

    init(asset: PHAsset, looks: LookStore, log: EditLog, saved: @escaping () -> Void) {
        self.asset = asset
        self.saved = saved
        _model = State(initialValue: EditorModel(looks: looks, log: log))
    }

    var body: some View {
        NavigationStack {
            Group {
                if case .failed(let text) = model.phase {
                    ContentUnavailableView("Can't edit this photo", systemImage: "photo.badge.exclamationmark", description: Text(text))
                } else {
                    VStack(spacing: 0) {
                        photo
                        tools
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
        .task { await model.open(asset) }
        .alert("Edit", isPresented: Binding { model.problem != nil } set: { _ in model.problem = nil }) {
            Button("OK") {}
        } message: {
            Text(model.problem ?? "")
        }
        .sensoryFeedback(.selection, trigger: tool)
        .sensoryFeedback(.impact, trigger: model.paused)
        .onChange(of: tool) { model.isCropping = tool == .crop }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", role: .cancel) { if model.hasChanges { asksDiscard = true } else { dismiss() } }
                .disabled(model.phase == .saving)
                .confirmationDialog("Discard your changes?", isPresented: $asksDiscard, titleVisibility: .visible) {
                    Button("Discard changes", role: .destructive) { dismiss() }
                }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu("Reset", systemImage: "arrow.uturn.backward") {
                Button("Clear all changes") { withAnimation { model.clear() } }
                if model.isChanged {
                    Button("Go back to the original", role: .destructive) { finish { await model.revert() } }
                }
            }
            .disabled(model.phase != .ready || (model.edit == PhotoEdit() && model.paused.isEmpty && !model.isChanged))
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .confirmationAction) {
            if model.phase == .saving {
                ProgressView()
            } else {
                Menu("Save") {
                    Button("Save to this photo", systemImage: "checkmark") { finish { await model.save(asCopy: false) } }
                    Button("Save as a copy", systemImage: "plus.square.on.square") { finish { await model.save(asCopy: true) } }
                }
                .buttonStyle(.glassProminent)
                .disabled(model.phase != .ready || !model.hasChanges)
            }
        }
    }

    private func finish(_ work: @escaping () async -> Bool) {
        Task {
            guard await work() else { return }
            saved()
            dismiss()
        }
    }

    private var showsBefore: Bool { isHolding && tool != .crop }

    /// Only after a moment, so that zooming doesn't flash the original.
    private var hold: some Gesture {
        LongPressGesture(minimumDuration: 0.25, maximumDistance: 12)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($isHolding) { value, isHolding, _ in
                if case .second(true, _) = value { isHolding = true }
            }
    }

    @ViewBuilder private var photo: some View {
        ZStack {
            if let picture = showsBefore ? model.before : model.picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFit()
                    .overlay { if tool == .crop { CropGuides(crop: model.edit.crop).transition(.opacity) } }
                    .accessibilityElement()
                    .accessibilityLabel(showsBefore ? "Original photo" : "Edited photo")
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(tool == .crop ? 16 : 0)
        .contentShape(.rect)
        .modifier(CropGestures(crop: $model.edit.crop, shape: model.shape, isActive: tool == .crop))
        .modifier(Zoom(isActive: tool != .crop))
        .simultaneousGesture(hold)
        .overlay(alignment: .top) {
            if showsBefore {
                Text("Original").font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 6).glassEffect()
            }
        }
    }

    private var tools: some View {
        VStack(spacing: 14) {
            Group {
                switch tool {
                case .looks: LooksTool(model: model)
                case .adjust: AdjustTool(model: model, settings: Setting.adjust).id(tool)
                case .effects: AdjustTool(model: model, settings: Setting.effects).id(tool)
                case .crop: CropTool(model: model, crop: $model.edit.crop)
                case .frame: FrameTool(frame: $model.edit.frame, caption: model.caption)
                }
            }
            .frame(height: 142)
            ToolBar(tool: $tool)
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
        .disabled(model.phase != .ready)
    }
}

/// The tools in a floating glass bar, as in Photos.
private struct ToolBar: View {
    @Binding var tool: EditorScreen.Tool
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 0) {
            ForEach(EditorScreen.Tool.allCases, id: \.self) { item in
                let isOn = item == tool
                Button { withAnimation(.snappy) { tool = item } } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.symbol).font(.system(size: 20, weight: .medium)).frame(height: 24)
                        Text(item.rawValue).font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .frame(width: 66, height: 52)
                    .background {
                        if isOn { Capsule().fill(.fill.secondary).matchedGeometryEffect(id: "selection", in: selection) }
                    }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.rawValue)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// Pinch or double-tap to look closer, and drag to look around. Changes nothing in the photo.
private struct Zoom: ViewModifier {
    let isActive: Bool
    @State private var scale = 1.0
    @State private var offset = CGSize.zero
    @State private var pinched: (scale: Double, offset: CGSize)?
    @State private var dragged: CGSize?
    @State private var size = CGSize(width: 1, height: 1)

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .offset(offset)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .clipped()
            .contentShape(.rect)
            .simultaneousGesture(drag, isEnabled: isActive && scale > 1)
            .simultaneousGesture(pinch, isEnabled: isActive)
            .simultaneousGesture(doubleTap, isEnabled: isActive)
            .onChange(of: isActive) { withAnimation(.snappy) { zoom(to: 1, at: .zero, from: (1, .zero)) } }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let from = pinched ?? (scale, offset)
                pinched = from
                zoom(to: from.scale * value.magnification, at: value.startLocation, from: from)
            }
            .onEnded { _ in pinched = nil }
    }

    private var drag: some Gesture {
        DragGesture()
            .onChanged { value in
                // Two fingers zoom, and that already moves the photo.
                guard pinched == nil else { return dragged = nil }
                let from = dragged ?? CGSize(width: offset.width - value.translation.width, height: offset.height - value.translation.height)
                dragged = from
                offset = inside(CGSize(width: from.width + value.translation.width, height: from.height + value.translation.height))
            }
            .onEnded { _ in dragged = nil }
    }

    private var doubleTap: some Gesture {
        SpatialTapGesture(count: 2).onEnded { tap in
            withAnimation(.snappy) { zoom(to: scale > 1 ? 1 : 3, at: tap.location, from: (scale, offset)) }
        }
    }

    /// Keeps the touched part of the photo under the fingers.
    private func zoom(to wanted: Double, at place: CGPoint, from: (scale: Double, offset: CGSize)) {
        let next = min(6, max(1, wanted))
        let (x, y) = (place.x - size.width / 2, place.y - size.height / 2)
        let change = next / from.scale
        scale = next
        offset = inside(CGSize(width: x - (x - from.offset.width) * change, height: y - (y - from.offset.height) * change))
    }

    private func inside(_ offset: CGSize) -> CGSize {
        let (x, y) = (size.width * (scale - 1) / 2, size.height * (scale - 1) / 2)
        return CGSize(width: min(x, max(-x, offset.width)), height: min(y, max(-y, offset.height)))
    }
}

/// The edge of what is kept, and lines to line things up with while it moves.
private struct CropGuides: View {
    let crop: Crop
    /// How many parts the lines cut each side into. Nil while nothing moves.
    @State private var parts: Int?

    var body: some View {
        ZStack {
            // Dark below white, to be seen on any photo.
            ForEach([3, 9], id: \.self) { count in
                ZStack {
                    GridLines(parts: count).stroke(.black.opacity(0.3), lineWidth: 1.5)
                    GridLines(parts: count).stroke(.white.opacity(count == 3 ? 0.85 : 0.6), lineWidth: count == 3 ? 0.8 : 0.5)
                }
                .opacity(parts == count ? 1 : 0)
            }
            Rectangle().strokeBorder(.white, lineWidth: 1)
            Corners().stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .square)).padding(-2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: crop) { old, new in
            if old.angle != new.angle || old.vertical != new.vertical || old.horizontal != new.horizontal {
                show(9)
            } else if old.zoom != new.zoom || old.x != new.x || old.y != new.y {
                show(3)
            }
        }
        .task(id: crop) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.3)) { parts = nil } }
        }
    }

    private func show(_ count: Int) {
        if parts != count { withAnimation(.easeOut(duration: 0.15)) { parts = count } }
    }
}

private struct GridLines: Shape {
    let parts: Int

    func path(in frame: CGRect) -> Path {
        Path { path in
            for line in 1..<parts {
                let share = Double(line) / Double(parts)
                path.move(to: CGPoint(x: frame.minX + frame.width * share, y: frame.minY))
                path.addLine(to: CGPoint(x: frame.minX + frame.width * share, y: frame.maxY))
                path.move(to: CGPoint(x: frame.minX, y: frame.minY + frame.height * share))
                path.addLine(to: CGPoint(x: frame.maxX, y: frame.minY + frame.height * share))
            }
        }
    }
}

private struct Corners: Shape {
    func path(in frame: CGRect) -> Path {
        let length = min(22, frame.width / 4, frame.height / 4)
        return Path { path in
            for (x, inX) in [(frame.minX, length), (frame.maxX, -length)] {
                for (y, inY) in [(frame.minY, length), (frame.maxY, -length)] {
                    path.move(to: CGPoint(x: x + inX, y: y))
                    path.addLine(to: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(x: x, y: y + inY))
                }
            }
        }
    }
}

/// Drag and pinch to choose the part to keep.
private struct CropGestures: ViewModifier {
    @Binding var crop: Crop
    let shape: Double
    let isActive: Bool
    @State private var start: Crop?
    @State private var size = CGSize(width: 1, height: 1)

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .gesture(drag.simultaneously(with: pinch), isEnabled: isActive)
    }

    private var drag: some Gesture {
        DragGesture()
            .onChanged { value in
                let from = start ?? crop
                start = from
                // About half the hidden part for a drag across half the screen.
                let speed = 4 / max(1, crop.zoom)
                crop.x = min(1, max(-1, from.x - value.translation.width / size.width * speed))
                crop.y = min(1, max(-1, from.y + value.translation.height / size.height * speed))
            }
            .onEnded { _ in start = nil }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let from = start ?? crop
                start = from
                crop.zoom = min(5, max(1, from.zoom * value.magnification))
            }
            .onEnded { _ in start = nil }
    }
}

private struct LooksTool: View {
    @Bindable var model: EditorModel
    @State private var isImporting = false
    @State private var isNaming = false
    @State private var name = ""
    @State private var deleting: Look?

    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    Menu {
                        Button("Import a LUT (.cube)", systemImage: "square.and.arrow.down") { isImporting = true }
                        Button("Save these colors as a look", systemImage: "plus") { isNaming = true }
                            .disabled(model.edit.color == ColorEdit() && model.edit.look == nil)
                    } label: {
                        tile("Add", isOn: false) { Image(systemName: "plus").font(.title2) }
                    }
                    Button { model.pick(nil) } label: {
                        tile("None", isOn: model.edit.look == nil) {
                            if let before = model.before { Image(decorative: before, scale: 1).resizable().scaledToFill() }
                        }
                    }
                    ForEach(model.looks.looks) { look in button(look) }
                }
                .padding(.horizontal)
                .buttonStyle(.plain)
            }
            .scrollIndicators(.hidden)
            if model.edit.look != nil {
                LabeledSlider(model: model, name: "Strength", path: \.strength, range: 0...1, usual: 1)
            } else {
                Text("Hold the photo to see the original").font(.footnote).foregroundStyle(.secondary).frame(height: 32)
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data, .data]) {
            if case .success(let file) = $0 { open(file) }
        }
        .alert("Name this look", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) { name = "" }
            Button("Save", action: save)
        } message: {
            Text("It keeps light and color, not effects, sharpness or cropping.")
        }
        .confirmationDialog("Delete this look?", isPresented: Binding { deleting != nil } set: { _ in deleting = nil }, titleVisibility: .visible) {
            Button("Delete look", role: .destructive) {
                guard let look = deleting else { return }
                if model.edit.look == look.id { model.pick(nil) }
                do { try model.looks.delete(look) } catch { model.problem = error.localizedDescription }
            }
        } message: {
            Text("Photos already saved with it don't change.")
        }
    }

    private func button(_ look: Look) -> some View {
        Button { model.pick(look.id) } label: {
            tile(look.name, isOn: model.edit.look == look.id) {
                if let sample = model.samples[look.id] { Image(decorative: sample, scale: 1).resizable().scaledToFill() }
            }
        }
        .contextMenu {
            if let file = look.file {
                ShareLink("Export LUT", item: file)
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = look }
            }
        }
    }

    private func tile(_ name: String, isOn: Bool, @ViewBuilder picture: () -> some View) -> some View {
        VStack(spacing: 5) {
            ZStack {
                Rectangle().fill(.fill.tertiary)
                picture()
            }
            .frame(width: 68, height: 68)
            .clipShape(.rect(cornerRadius: 14))
            .overlay { if isOn { RoundedRectangle(cornerRadius: 14).strokeBorder(.tint, lineWidth: 3) } }
            Text(name).font(.caption.weight(isOn ? .semibold : .regular)).lineLimit(1).frame(width: 68)
        }
        // Without this, the hidden sides of a wide photo take taps meant for the next look.
        .contentShape([.interaction, .accessibility], .rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name == "Add" ? "Add a look" : name == "None" ? "No look" : "Look \(name)")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    private func open(_ file: URL) {
        Task {
            do {
                model.pick(try await model.looks.importLook(from: file))
                model.edit.strength = 1
                await model.loadSamples()
            } catch {
                model.problem = error.localizedDescription
            }
        }
    }

    private func save() {
        let title = name.trimmingCharacters(in: .whitespaces)
        name = ""
        guard !title.isEmpty else { return }
        Task {
            do {
                try model.looks.save(await model.currentCube(), named: title)
                await model.loadSamples()
            } catch {
                model.problem = error.localizedDescription
            }
        }
    }
}

private struct Setting: Identifiable {
    let name: String
    let symbol: String
    let path: WritableKeyPath<PhotoEdit, Double>
    var range = -1.0...1.0
    var id: String { name }

    @MainActor static let effects = [
        Setting(name: "Haze", symbol: "cloud.fog", path: \.effects.haze),
        Setting(name: "Glow", symbol: "sparkles", path: \.effects.glow, range: 0...1),
        Setting(name: "Halation", symbol: "lightbulb", path: \.effects.halation, range: 0...1),
        Setting(name: "Light leak", symbol: "sun.horizon", path: \.effects.leak, range: 0...1),
        Setting(name: "Grain", symbol: "circle.dotted", path: \.effects.grain, range: 0...1),
        Setting(name: "Vignette", symbol: "camera.filters", path: \.vignette),
    ]

    @MainActor static let adjust = [
        Setting(name: "Exposure", symbol: "plusminus.circle", path: \.color.exposure),
        Setting(name: "Contrast", symbol: "circle.lefthalf.filled", path: \.color.contrast),
        Setting(name: "Highlights", symbol: "sun.max", path: \.color.highlights),
        Setting(name: "Shadows", symbol: "moon", path: \.color.shadows),
        Setting(name: "Warmth", symbol: "thermometer.medium", path: \.color.warmth),
        Setting(name: "Tint", symbol: "drop.halffull", path: \.color.tint),
        Setting(name: "Vibrance", symbol: "wand.and.sparkles", path: \.color.vibrance),
        Setting(name: "Saturation", symbol: "paintpalette", path: \.color.saturation),
        Setting(name: "Sharpness", symbol: "triangle", path: \.sharpness, range: 0...1),
    ]
}

private struct AdjustTool: View {
    let model: EditorModel
    let settings: [Setting]
    @State private var picked: String?

    private var chosen: String { picked ?? settings[0].name }

    var body: some View {
        VStack(spacing: 14) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(settings) { setting in
                        let isOn = chosen == setting.name
                        let isPaused = model.paused[setting.path] != nil
                        Button { picked = setting.name } label: {
                            VStack(spacing: 5) {
                                Image(systemName: setting.symbol)
                                    .font(.title3)
                                    .opacity(isPaused ? 0.35 : 1)
                                    .frame(width: 46, height: 46)
                                    .background(isOn ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.fill.tertiary), in: .circle)
                                    .overlay(alignment: .topTrailing) {
                                        if isPaused {
                                            Circle().strokeBorder(.tint, lineWidth: 1.5).frame(width: 8, height: 8)
                                        } else if model.edit[keyPath: setting.path] != 0 {
                                            Circle().fill(.tint).frame(width: 8, height: 8)
                                        }
                                    }
                                Text(setting.name).font(.caption).lineLimit(1)
                            }
                            .frame(width: 74)
                            .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(TapGesture(count: 2).onEnded { model.togglePause(setting.path) })
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 10)
            }
            .scrollIndicators(.hidden)
            if let setting = settings.first(where: { $0.name == chosen }) {
                LabeledSlider(model: model, name: setting.name, path: setting.path, range: setting.range)
            }
        }
    }
}

private struct CropTool: View {
    let model: EditorModel
    @Binding var crop: Crop
    @State private var slant = Slant.straighten

    private enum Slant: String, CaseIterable {
        case straighten = "Straighten", vertical = "Vertical", horizontal = "Horizontal"

        var symbol: String {
            switch self {
            case .straighten: "level"
            case .vertical: "trapezoid.and.line.vertical"
            case .horizontal: "trapezoid.and.line.horizontal"
            }
        }

        var path: WritableKeyPath<PhotoEdit, Double> {
            switch self {
            case .straighten: \.crop.angle
            case .vertical: \.crop.vertical
            case .horizontal: \.crop.horizontal
            }
        }
    }

    private static let shapes: [(name: String, aspect: Double?)] = [
        ("Original", nil), ("Square", 1), ("4:5", 4.0 / 5), ("9:16", 9.0 / 16), ("3:4", 3.0 / 4),
        ("16:9", 16.0 / 9), ("3:2", 3.0 / 2),
    ]

    var body: some View {
        VStack(spacing: 14) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Button("Turn right", systemImage: "rotate.right") { withAnimation { crop.turns = (crop.turns + 1) % 4 } }
                    Button("Flip", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") { crop.isFlipped.toggle() }
                        .padding(.trailing, 6)
                    ForEach(Self.shapes, id: \.name) { shape in
                        Button { crop.aspect = shape.aspect } label: { Text(shape.name).labelStyle(.titleOnly) }
                            .tint(crop.aspect == shape.aspect ? .orange : .primary)
                            .accessibilityAddTraits(crop.aspect == shape.aspect ? .isSelected : [])
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
            HStack(spacing: 8) {
                ForEach(Slant.allCases, id: \.self) { item in
                    Button(item.rawValue, systemImage: item.symbol) { slant = item }
                        .tint(slant == item ? .orange : .primary)
                        .accessibilityAddTraits(slant == item ? .isSelected : [])
                }
            }
            .font(.footnote.weight(.medium))
            .lineLimit(1)
            .buttonStyle(.glass)
            .controlSize(.small)
            if slant == .straighten {
                LabeledSlider(model: model, name: slant.rawValue, path: slant.path, range: -20...20, unit: "°")
            } else {
                LabeledSlider(model: model, name: slant.rawValue, path: slant.path, range: -1...1)
            }
        }
    }
}

/// A border, its shape, and how the photo was taken.
private struct FrameTool: View {
    @Binding var frame: Frame
    /// Nil when the photo's file doesn't say.
    let caption: Frame.Caption?

    private static let shapes: [(name: String, aspect: Double?)] = [("Photo", nil), ("4:5", 4.0 / 5), ("Square", 1), ("9:16", 9.0 / 16)]

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                choice("None", isOn: frame.color == nil) { frame = Frame() }
                choice("White", isOn: frame.color == .white) { frame.color = .white }
                choice("Black", isOn: frame.color == .black) { frame.color = .black }
            }
            HStack(spacing: 8) {
                ForEach(Self.shapes, id: \.name) { shape in
                    choice(shape.name, isOn: frame.color != nil && frame.aspect == shape.aspect) { frame.aspect = shape.aspect }
                }
            }
            .disabled(frame.color == nil)
            Toggle("Camera and settings", isOn: Binding { frame.caption != nil } set: { frame.caption = $0 ? caption : nil })
                .disabled(frame.color == nil || caption == nil && frame.caption == nil)
                .padding(.horizontal, 24)
        }
        .buttonStyle(.glass)
    }

    private func choice(_ name: String, isOn: Bool, pick: @escaping () -> Void) -> some View {
        Button(name) { withAnimation(.snappy) { pick() } }
            .tint(isOn ? .orange : .primary)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A slider with its name and number. Tapping the number sets it back, and a double tap on the slider turns it off and on.
private struct LabeledSlider: View {
    let model: EditorModel
    let name: String
    let path: WritableKeyPath<PhotoEdit, Double>
    let range: ClosedRange<Double>
    var unit = ""
    /// Where it starts, and goes back to.
    var usual = 0.0

    private var isPaused: Bool { model.paused[path] != nil }

    private var number: String {
        if isPaused { return "Off" }
        let value = model.edit[keyPath: path]
        let shown = unit.isEmpty ? value * 100 : value
        return (shown > 0.5 && range.lowerBound < 0 ? "+" : "") + shown.formatted(.number.precision(.fractionLength(0))) + unit
    }

    var body: some View {
        HStack(spacing: 14) {
            Slider(value: Binding { model.edit[keyPath: path] } set: { model.set(path, to: $0) }, in: range) { Text(name) }
                .simultaneousGesture(TapGesture(count: 2).onEnded { model.togglePause(path) })
            Button(number) { if isPaused { model.togglePause(path) } else { model.set(path, to: usual) } }
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .frame(width: 48, alignment: .trailing)
                .accessibilityLabel(isPaused ? "Turn \(name) on" : "Set \(name) back")
        }
        .frame(height: 32)
        .padding(.horizontal)
    }
}
