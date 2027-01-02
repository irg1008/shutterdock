import EditKit
import SwiftUI
import UniformTypeIdentifiers

/// All looks behind the first button, then none, then the favorites, in the same way as the effects in Lens.
struct LooksTool: View {
    @Bindable var model: EditorModel
    @State private var isPicking = false
    @State private var dragged: Look.ID?
    @State private var wanted: ProRequest?
    @Environment(ProStore.self) private var pro
    @AppStorage("lookFavorites") private var favorites = LookFavorites()

    private var order: Binding<[Look]> { Binding { favorites.looks(in: model.looks) } set: { favorites.ids = $0.map(\.id) } }

    /// The look in use and the ones tried before it show even when they aren't favorites.
    private var shown: [Look] {
        let kept = favorites.looks(in: model.looks)
        let used = model.edit.look.map { model.tried.contains($0) ? [] : [$0] } ?? []
        let others = (used + model.tried).filter { id in !kept.contains { $0.id == id } }
        return others.compactMap { id in model.looks.looks.first { $0.id == id } } + kept
    }

    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    Button { isPicking = true } label: { PhotoTile(name: "All looks", symbol: "plus").frame(width: 72) }
                        .accessibilityLabel("All looks")
                    Button { model.pick(nil) } label: {
                        PhotoTile(name: "None", sample: model.before, isOn: model.edit.look == nil).frame(width: 72)
                    }
                    .accessibilityLabel("No look")
                    ForEach(shown) { look in
                        let isLocked = pro.locks(look, in: model)
                        Button {
                            if isLocked { wanted = ProRequest(look: look) { model.pick(look.id) } } else { model.pick(look.id) }
                        } label: {
                            PhotoTile(name: look.name, sample: model.samples[look.id], isOn: model.edit.look == look.id, isPro: isLocked)
                                .frame(width: 72)
                        }
                        .modifier(LookOptions(model: model, look: look))
                        .modifier(FavoriteDrag(item: look, name: look.name.translated, items: order, dragged: $dragged))
                        .accessibilityLabel("Look \(look.name.translated)")
                    }
                }
                .padding(.horizontal)
                .buttonStyle(.plain)
            }
            .scrollIndicators(.hidden)
            if model.edit.look != nil {
                LabeledSlider(model: model, name: "Strength", path: \.strength, range: 0...1, usual: 1)
            } else {
                Text("Hold a look to move or remove it").font(.footnote).foregroundStyle(.secondary).frame(height: 32)
            }
        }
        .sheet(isPresented: $isPicking) { LookPicker(model: model) }
        // A file can bring one from outside while this is open.
        .onChange(of: model.looks.looks) { Task { await model.loadSamples() } }
        .proSheet($wanted)
        .sensoryFeedback(.selection, trigger: favorites)
    }
}

/// Every look, shown on the photo itself.
struct LookPicker: View {
    let model: EditorModel
    /// Always open beside the photo, instead of in a sheet.
    var isPanel = false
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lookFavorites") private var favorites = LookFavorites()
    @State private var isImporting = false
    @State private var isNaming = false
    @State private var problem: String?
    @State private var search = ""
    @State private var dragged: Look.ID?
    @State private var wanted: ProRequest?
    @Environment(ProStore.self) private var pro

    private var order: Binding<[Look]> { Binding { favorites.looks(in: model.looks) } set: { favorites.ids = $0.map(\.id) } }
    private var found: [Look] { model.looks.looks.filter { $0.name.translated.localizedStandardContains(search) } }
    private var canSave: Bool { model.edit.color != ColorEdit() || model.edit.look != nil }

    var body: some View {
        Group {
            if isPanel {
                VStack(spacing: 6) {
                    if model.edit.look != nil { LabeledSlider(model: model, name: "Strength", path: \.strength, range: 0...1, usual: 1, showsName: true) }
                    list
                }
            } else {
                NavigationStack {
                    list
                        // At the top: on iOS 27, with the field floating at the bottom, the list takes no taps once the sheet has grown.
                        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search looks")
                        .navigationTitle("Looks")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Close", role: .close) { dismiss() } }
                        }
                }
                .presentationDetents([.medium, .large])
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data, .data], allowsMultipleSelection: true) {
            if case .success(let files) = $0 { open(files) }
        }
        .onChange(of: model.looks.looks) { Task { await model.loadSamples() } }
        .proSheet($wanted)
        // Not an alert: over a list with a search field, iOS closes it as soon as the keyboard comes up.
        .sheet(isPresented: $isNaming) { LookNaming(save: save) }
        .alert("Looks", isPresented: Binding { problem != nil } set: { _ in problem = nil }) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
    }

    private var list: some View {
        let kept = favorites.looks(in: model.looks)
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if search.isEmpty {
                    if !kept.isEmpty || isPanel {
                        TileSection(title: "Favorites") {
                            if isPanel {
                                Button { model.pick(nil) } label: { PhotoTile(name: "None", sample: model.before, isOn: model.edit.look == nil) }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("No look")
                            }
                            ForEach(kept) { look in
                                tile(look, inFavorites: true)
                                    .modifier(FavoriteDrag(item: look, name: look.name.translated, items: order, dragged: $dragged))
                            }
                        }
                    }
                    ForEach(Look.Group.allCases, id: \.self) { group in
                        let looks = model.looks.looks.filter { $0.group == group }
                        // Nothing gives a secret away before it's found.
                        if !looks.isEmpty { TileSection(title: group.rawValue) { ForEach(looks) { look in tile(look) } } }
                    }
                    own
                } else if found.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else {
                    TileSection(title: "Looks") { ForEach(found) { look in tile(look) } }
                }
            }
            .padding(.vertical)
        }
    }

    /// A panel stays open, and closing it here would close the editor.
    private func close() { if !isPanel { dismiss() } }

    /// The user's own looks, with the two ways to get one.
    private var own: some View {
        VStack(alignment: .leading, spacing: 12) {
            TileSection(title: "My looks") { ForEach(model.looks.looks.filter { $0.file != nil }) { look in tile(look) } }
            VStack(alignment: .leading, spacing: 10) {
                Button { isNaming = true } label: { Label("Save my edit as a look", systemImage: "plus").frame(maxWidth: .infinity) }
                    .disabled(!canSave)
                Button { isImporting = true } label: { Label("Import LUTs", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity) }
                Text("Save the light and color of this photo to use them on others, or bring .cube files from another program.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .padding(.horizontal)
        }
    }

    private func tile(_ look: Look, inFavorites: Bool = false) -> some View {
        let isLocked = pro.locks(look, in: model)
        return Button {
            if isLocked { wanted = ProRequest(look: look) { choose(look) } } else { choose(look) }
        } label: {
            PhotoTile(
                name: look.name, sample: model.samples[look.id], isOn: model.edit.look == look.id,
                isFavorite: favorites.ids.contains(look.id), isPro: isLocked)
        }
        .buttonStyle(.plain)
        .modifier(LookOptions(model: model, look: look))
        .accessibilityLabel(inFavorites ? "Favorite \(look.name.translated)" : LocalizedStringKey(look.name.translated))
    }

    private func choose(_ look: Look) {
        model.pick(look.id)
        close()
    }

    /// One is used right away. Several only join the list.
    private func open(_ files: [URL]) {
        Task {
            guard files.count == 1, let file = files.first else {
                let result = await model.looks.importLooks(from: files)
                await model.loadSamples()
                return problem = files.isEmpty ? nil : LookStore.report(result)
            }
            do {
                let id = try await model.looks.importLook(from: file)
                if !favorites.ids.contains(id) { favorites.ids.insert(id, at: 0) }
                model.pick(id)
                model.edit.strength = 1
                await model.loadSamples()
                close()
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func save(as title: String) {
        Task {
            do {
                favorites.ids.insert(try model.looks.save(await model.combinedCube(), named: title), at: 0)
                await model.loadSamples()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

private struct LookNaming: View {
    let save: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var isTyping: Bool

    private var title: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .focused($isTyping)
                        .submitLabel(.done)
                        .onSubmit(finish)
                } footer: {
                    Text("It keeps light and color, not effects, sharpness or cropping.")
                }
            }
            .navigationTitle("Name this look")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: finish).disabled(title.isEmpty) }
            }
        }
        .presentationDetents([.height(220)])
        .onAppear { isTyping = true }
    }

    private func finish() {
        guard !title.isEmpty else { return }
        save(title)
        dismiss()
    }
}

/// Holding a look: favorites for all of them, and a file to export or delete for the user's own.
private struct LookOptions: ViewModifier {
    let model: EditorModel
    let look: Look
    @AppStorage("lookFavorites") private var favorites = LookFavorites()
    @State private var isDeleting = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                FavoriteButton(isFavorite: favorites.ids.contains(look.id)) { favorites.toggle(look.id) }
                if let file = look.file {
                    ShareLink("Export LUT", item: file)
                    Button("Delete", systemImage: "trash", role: .destructive) { isDeleting = true }
                }
            }
            .confirmationDialog("Delete this look?", isPresented: $isDeleting, titleVisibility: .visible) {
                Button("Delete look", role: .destructive) {
                    if model.edit.look == look.id { model.pick(nil) }
                    do {
                        try model.looks.delete(look)
                        favorites.ids.removeAll { $0 == look.id }
                    } catch {
                        model.problem = error.localizedDescription
                    }
                }
            } message: {
                Text("Photos already saved with it don't change.")
            }
    }
}

/// Starts with the looks that come with the app, until the first change.
private struct LookFavorites: RawRepresentable, Equatable {
    var ids = ["Vivid", "Golden", "Cool", "Soft", "Mono", "Noir"].map { "app:" + $0 }

    init() {}
    // No file name has a slash in it.
    init?(rawValue: String) { ids = rawValue.split(separator: "/").map(String.init) }
    var rawValue: String { ids.joined(separator: "/") }

    @MainActor func looks(in store: LookStore) -> [Look] { ids.compactMap { id in store.looks.first { $0.id == id } } }

    mutating func toggle(_ id: String) {
        if let index = ids.firstIndex(of: id) { ids.remove(at: index) } else { ids.append(id) }
    }
}

private extension ProStore {
    /// A look that the photo already had stays free to use on it.
    func locks(_ look: Look, in model: EditorModel) -> Bool {
        locks(look) && model.edit.look != look.id && !model.tried.contains(look.id)
    }
}
