import EditKit
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// Looks, light and color, and cropping for one photo of the Library.
struct EditorScreen: View {
    let asset: PHAsset
    /// Gets the new photo when the edit was saved as a copy.
    let saved: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var model: EditorModel
    @State private var tool = Tool.looks
    /// The layer of the lens that the controls change.
    @State private var layer: UUID?
    @State private var lensControl = LensLayer.Control.strength
    @State private var showsOriginal = false
    @State private var asksDiscard = false
    @State private var showsCurves = false
    @State private var channel = CurveChannel.all
    @Environment(EditClipboard.self) private var clipboard

    enum Tool: String, CaseIterable {
        case looks = "Looks", adjust = "Adjust", effects = "Effects", lens = "Lens", crop = "Crop", frame = "Frame"

        var symbol: String {
            switch self {
            case .looks: "camera.filters"
            case .adjust: "dial.low"
            case .effects: "sparkles"
            case .lens: "camera.aperture"
            case .crop: "crop.rotate"
            case .frame: "photo.artframe"
            }
        }
    }

    init(asset: PHAsset, looks: LookStore, log: EditLog, saved: @escaping (String?) -> Void) {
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
                    photo.overlay(alignment: .bottom) { curve }.safeAreaInset(edge: .bottom, spacing: 0) { tools }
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
        .onChange(of: placesLight) { model.isPlacingLight = placesLight }
    }

    private var chosenLayer: LensLayer? { model.edit.lens.layers.first { $0.id == layer } ?? model.edit.lens.layers.last }
    private var placesLight: Bool { light != nil }

    /// Where the light of the chosen layer is. Every layer has its own.
    private var light: Binding<CGPoint>? {
        guard tool == .lens, let chosen = chosenLayer, chosen.kind.hasPlace, !chosen.isHidden else { return nil }
        return Binding {
            CGPoint(x: chosen.x, y: 1 - chosen.y)
        } set: { place in
            guard let index = model.edit.lens.layers.firstIndex(where: { $0.id == chosen.id }) else { return }
            var edit = model.edit
            (edit.lens.layers[index].x, edit.lens.layers[index].y) = (place.x, 1 - place.y)
            model.edit = edit
        }
    }

    /// Two fingers move, scale and turn the chosen light, as with a sticker. Effects on the edges have nothing to move.
    private var handled: ((ZoomStage.Handling) -> Void)? {
        guard tool == .lens, let chosen = chosenLayer, chosen.kind.isLight, !chosen.isHidden else { return nil }
        return { handling in
            guard let index = model.edit.lens.layers.firstIndex(where: { $0.id == chosen.id }) else { return }
            var edit = model.edit
            switch handling {
            case .startsTurning:
                if chosen.kind.controls.contains(.turn) { lensControl = .turn }
                return
            case .startsScaling:
                lensControl = .size
                return
            case .turned(let degrees): edit.lens.layers[index].turn(by: degrees)
            case .scaled(let factor): edit.lens.layers[index].grow(by: factor)
            case .moved(let right, let up): edit.lens.layers[index].move(right, up)
            }
            model.edit = edit
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", role: .cancel) { if model.hasChanges { asksDiscard = true } else { dismiss() } }
                .disabled(model.phase == .saving)
                .confirmationDialog("Discard your changes?", isPresented: $asksDiscard, titleVisibility: .visible) {
                    Button("Discard changes", role: .destructive) { dismiss() }
                }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Undo", systemImage: "arrow.uturn.backward") { withAnimation(.snappy) { model.undo() } }
                .disabled(model.phase != .ready || !model.canUndo)
            Button("Redo", systemImage: "arrow.uturn.forward") { withAnimation(.snappy) { model.redo() } }
                .disabled(model.phase != .ready || !model.canRedo)
            Menu("More", systemImage: "ellipsis") {
                Button("Copy edit", systemImage: "doc.on.doc") { clipboard.copy(model.edit) }
                    .disabled(model.edit == PhotoEdit())
                Button("Paste edit", systemImage: "doc.on.clipboard") {
                    if let edit = clipboard.edit { withAnimation { model.paste(edit) } }
                }
                .disabled(clipboard.edit == nil)
                Divider()
                Button("Clear all changes", systemImage: "eraser") { withAnimation { model.clear() } }
                    .disabled(model.edit == PhotoEdit() && model.paused.isEmpty)
                if model.isChanged {
                    Button("Go back to the original", systemImage: "arrow.counterclockwise", role: .destructive) { finish { await model.revert() } }
                }
            }
            .disabled(model.phase != .ready)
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

    /// Over the photo, so that both can be seen together.
    @ViewBuilder private var curve: some View {
        if tool == .adjust, showsCurves, model.phase == .ready {
            CurveGraph(curve: Binding { model.edit[keyPath: channel.path] } set: { model.edit[keyPath: channel.path] = $0 }, channel: channel)
                .frame(width: 250, height: 250)
                .padding(.bottom, 10)
                .transition(.opacity)
        }
    }

    private func finish(_ work: @escaping () async -> Bool) {
        Task {
            guard await work() else { return }
            saved(model.copy)
            dismiss()
        }
    }

    /// Reaches behind the buttons and tools, where a zoomed photo and the cut-off part show.
    private var photo: some View {
        GeometryReader { space in
            let covered = space.safeAreaInsets
            ZStack {
                if let whole = model.whole {
                    CropStage(whole: whole, crop: $model.edit.crop, covered: covered).transition(.opacity)
                } else if let picture = model.picture {
                    ZoomStage(
                        picture: picture, original: model.before, covered: covered, margin: tool == .lens ? 36 : 0,
                        light: light, handled: handled, showsOriginal: $showsOriginal
                    )
                        .transition(.opacity)
                } else {
                    ProgressView().controlSize(.large)
                }
            }
            .frame(
                width: space.size.width + covered.leading + covered.trailing,
                height: space.size.height + covered.top + covered.bottom
            )
            .overlay(alignment: .top) {
                if showsOriginal {
                    Text("Original").font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 6).glassEffect()
                        .padding(.top, covered.top + 8)
                }
            }
            .offset(x: -covered.leading, y: -covered.top)
        }
        .animation(.easeInOut(duration: 0.2), value: model.whole == nil)
        .background(.black)
    }

    private var tools: some View {
        VStack(spacing: 14) {
            Group {
                switch tool {
                case .looks: LooksTool(model: model)
                case .adjust: AdjustTool(model: model, settings: Setting.adjust, showsCurves: $showsCurves, channel: $channel).id(tool)
                case .effects: AdjustTool(model: model, settings: Setting.effects).id(tool)
                case .lens: LensTool(model: model, picked: $layer, control: $lensControl, chosen: chosenLayer)
                case .crop: CropTool(model: model, crop: $model.edit.crop)
                case .frame: FrameTool(frame: $model.edit.frame, caption: model.caption)
                }
            }
            .frame(height: 142)
            ToolBar(tool: $tool)
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .background {
            // Keeps the tools readable over a zoomed photo. It starts where a photo that isn't zoomed ends.
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.75), location: 0.1), .init(color: .black.opacity(0.9), location: 1)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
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
                        Text(item.rawValue.translated).font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .frame(width: 56, height: 52)
                    .background {
                        if isOn { Capsule().fill(.fill.secondary).matchedGeometryEffect(id: "selection", in: selection) }
                    }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.rawValue.translated)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// The edge of what is kept, and lines to line things up with while it moves.
struct CropGuides: View {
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
            Text(name.translated).font(.caption.weight(isOn ? .semibold : .regular)).lineLimit(1).frame(width: 68)
        }
        // Without this, the hidden sides of a wide photo take taps meant for the next look.
        .contentShape([.interaction, .accessibility], .rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name == "Add" ? "Add a look" : name == "None" ? "No look" : "Look \(name.translated)")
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
                try model.looks.save(await model.combinedCube(), named: title)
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
        Setting(name: "Whites", symbol: "circle", path: \.color.whites),
        Setting(name: "Blacks", symbol: "circle.fill", path: \.color.blacks),
        Setting(name: "Warmth", symbol: "thermometer.medium", path: \.color.warmth),
        Setting(name: "Tint", symbol: "drop.halffull", path: \.color.tint),
        Setting(name: "Vibrance", symbol: "wand.and.sparkles", path: \.color.vibrance),
        Setting(name: "Saturation", symbol: "paintpalette", path: \.color.saturation),
        Setting(name: "Clarity", symbol: "circle.hexagongrid", path: \.clarity),
        Setting(name: "Sharpness", symbol: "triangle", path: \.sharpness, range: 0...1),
    ]
}

private struct AdjustTool: View {
    let model: EditorModel
    let settings: [Setting]
    /// Nil for tools without curves.
    var showsCurves: Binding<Bool>?
    var channel: Binding<CurveChannel>?
    @State private var picked: String?

    private var isOnCurves: Bool { showsCurves?.wrappedValue == true }
    private var chosen: String? { isOnCurves ? nil : picked ?? settings[0].name }

    private func tile(_ name: String, _ symbol: String, isOn: Bool, isPaused: Bool, isChanged: Bool) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.title3)
                .opacity(isPaused ? 0.35 : 1)
                .frame(width: 46, height: 46)
                .background(isOn ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.fill.tertiary), in: .circle)
                .overlay(alignment: .topTrailing) {
                    if isPaused {
                        Circle().strokeBorder(.tint, lineWidth: 1.5).frame(width: 8, height: 8)
                    } else if isChanged {
                        Circle().fill(.tint).frame(width: 8, height: 8)
                    }
                }
            Text(name.translated).font(.caption).lineLimit(1)
        }
        .frame(width: 74)
        .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
    }

    var body: some View {
        VStack(spacing: 14) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    if let showsCurves {
                        Button { withAnimation(.snappy) { showsCurves.wrappedValue = true } } label: {
                            tile("Curves", "point.topleft.down.to.point.bottomright.curvepath", isOn: isOnCurves, isPaused: false, isChanged: model.edit.color.curves != Curves())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOnCurves ? .isSelected : [])
                    }
                    ForEach(settings) { setting in
                        let isOn = chosen == setting.name
                        let isPaused = model.paused[setting.path] != nil
                        Button {
                            picked = setting.name
                            withAnimation(.snappy) { showsCurves?.wrappedValue = false }
                        } label: {
                            tile(setting.name, setting.symbol, isOn: isOn, isPaused: isPaused, isChanged: model.edit[keyPath: setting.path] != 0)
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(TapGesture(count: 2).onEnded { model.togglePause(setting.path) })
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 10)
            }
            .scrollIndicators(.hidden)
            if let channel, isOnCurves {
                CurveChannels(edit: model.edit, channel: channel) { model.edit[keyPath: channel.wrappedValue.path] = Curve() }
            } else if let setting = settings.first(where: { $0.name == chosen }) {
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
                        Button { crop.aspect = shape.aspect } label: { Text(shape.name.translated).labelStyle(.titleOnly) }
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
                    Button(item.rawValue.translated, systemImage: item.symbol) { slant = item }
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
        Button(name.translated) { withAnimation(.snappy) { pick() } }
            .tint(isOn ? .orange : .primary)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A slider with its name and number. Tapping the number sets it back, and a double tap on the slider turns it off and on.
struct LabeledSlider: View {
    let model: EditorModel
    let name: String
    let path: WritableKeyPath<PhotoEdit, Double>
    let range: ClosedRange<Double>
    var unit = ""
    /// Where it starts, and goes back to.
    var usual = 0.0
    /// Whether a double tap turns it off. Otherwise that sets it back.
    var canPause = true

    /// Tapping nudges a slider a little. These undo that when it was a double tap.
    @State private var touched: (value: Double, at: Date)?
    @State private var quietUntil = Date.distantPast
    @State private var toggles = 0

    private var isPaused: Bool { model.paused[path] != nil }

    private func slide(to value: Double) {
        guard Date.now > quietUntil else { return }
        let nudge = 0.03 * (range.upperBound - range.lowerBound)
        if isPaused, abs(value - model.edit[keyPath: path]) < nudge { return }
        model.set(path, to: value)
    }

    private func toggle() {
        guard canPause else {
            model.set(path, to: usual)
            (touched, quietUntil, toggles) = (nil, .now + 0.3, toggles + 1)
            return
        }
        if !isPaused, let touched, Date.now.timeIntervalSince(touched.at) < 1 { model.set(path, to: touched.value) }
        model.togglePause(path)
        touched = nil
        quietUntil = .now + 0.3
        // A slider ignores a new value while it's being touched, so a new one takes its place.
        toggles += 1
    }

    private var number: String {
        if isPaused { return "Off".translated }
        let value = model.edit[keyPath: path]
        let shown = unit.isEmpty ? value * 100 : value
        return (shown > 0.5 && range.lowerBound < 0 ? "+" : "") + shown.formatted(.number.precision(.fractionLength(0))) + unit
    }

    var body: some View {
        HStack(spacing: 14) {
            Slider(value: Binding { model.edit[keyPath: path] } set: { slide(to: $0) }, in: range) {
                Text(name.translated)
            } onEditingChanged: { isTouched in
                guard isTouched else { return }
                // The first of two taps has the value from before both.
                if let touched, Date.now.timeIntervalSince(touched.at) < 0.6 { return }
                touched = (model.edit[keyPath: path], .now)
            }
            .id(toggles)
            .simultaneousGesture(TapGesture(count: 2).onEnded(toggle))
            Button(number) { if isPaused { model.togglePause(path) } else { model.set(path, to: usual) } }
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .frame(width: 48, alignment: .trailing)
                .accessibilityLabel(isPaused ? "Turn \(name.translated) on" : "Set \(name.translated) back")
        }
        .frame(height: 32)
        .padding(.horizontal)
    }
}
