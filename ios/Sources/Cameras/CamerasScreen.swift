import CameraKit
import Photos
import SwiftUI

struct CamerasScreen: View {
    @Environment(LibraryModel.self) private var library
    @AppStorage("lastCamera") private var lastBrand = Brand.fujifilm
    /// Set once something was added or removed. Before that, it follows what earlier versions left.
    @AppStorage("brands") private var chosen: String?
    @State private var path: [Brand] = []
    @State private var gallery: GalleryModel?
    @State private var opened: OwnedCamera?
    @State private var showsSettings = false
    @State private var isAdding = false
    @State private var next: ImportSource?
    @State private var isPicking = false
    @State private var isPickingFiles = false
    @State private var files = FileImport()
    @State private var half = 0.0
    @Environment(\.isWide) private var isWide
    private let actions = QuickActions.shared

    private var brands: [Brand] {
        let added = chosen.map { $0.split(separator: ",").compactMap { Brand(rawValue: String($0)) } } ?? used
        return added.filter { $0 == lastBrand } + added.filter { $0 != lastBrand }
    }

    private var used: [Brand] {
        Brand.allCases.filter { brand in
            UserDefaults.standard.object(forKey: "downloaded-\(brand.rawValue)") != nil
                || library.cameras.contains { $0.name.hasPrefix("\(brand.name) ") }
        }
    }

    private var otherCameras: [OwnedCamera] {
        library.cameras.filter { camera in !brands.contains { camera.name.hasPrefix("\($0.name) ") } }
    }

    /// An open photo takes the place of the list.
    private var showsList: Bool { isWide && (path.isEmpty || gallery?.opened == nil) && !(opened != nil && library.isPhotoOpen) }

    var body: some View {
        HStack(spacing: 0) {
            if showsList { NavigationStack { list }.frame(width: half) }
            NavigationStack(path: $path) {
                Group {
                    if isWide {
                        ContentUnavailableView("Pick a camera", systemImage: "camera", description: Text("Its photos open here."))
                    } else {
                        list
                    }
                }
                .navigationDestination(for: Brand.self) { _ in
                    // A widget can go from one camera straight to another, whose screen has to start anew to connect.
                    if let gallery { GalleryScreen(model: gallery).id(ObjectIdentifier(gallery)) }
                }
                .navigationDestination(item: $opened) { CameraPhotos(camera: $0) }
            }
        }
        .measuresHalf($half)
        .animation(.snappy, value: showsList)
        .onChange(of: actions.wanted, initial: true) { run() }
        .sheet(isPresented: $showsSettings) { SettingsScreen() }
        .sheet(isPresented: $isAdding) {
            // These can only open once this sheet is gone.
            if let next { open(next) }
            next = nil
        } content: {
            AddScreen(added: brands, add: add) { next = $0 }
        }
        .iPhonePhotosPicker(isPresented: $isPicking)
        .fileImporter(isPresented: $isPickingFiles, allowedContentTypes: FileImport.types, allowsMultipleSelection: true) {
            switch $0 {
            case .success(let picked): files.start(picked, library: library) { showImported($0) }
            case .failure(let error): files.message = error.localizedDescription
            }
        }
        .alert("Import", isPresented: Binding { files.message != nil } set: { _ in files.message = nil }) {
            Button("OK") {}
        } message: {
            Text(files.message ?? "")
        }
        // Without photos, a camera is no longer listed here, so its page closes too.
        .onChange(of: library.cameras) { _, cameras in
            if let opened, !cameras.contains(where: { $0.name == opened.name }) { self.opened = nil }
        }
        .onChange(of: path) {
            guard path.isEmpty else { return }
            gallery?.opened = nil
            // Going back keeps the camera connected, unless it hadn't answered yet.
            if gallery?.phase != .ready { disconnect() }
            library.reload()
        }
        .task { library.reload() }
    }

    private var list: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 12) {
                    PageTitle(title: String(localized: "Cameras"))
                    // One over the other, so that choosing the first camera fades between them instead of pushing everything around.
                    ZStack(alignment: .top) {
                        if brands.isEmpty {
                            start.transition(.opacity.animation(.easeOut(duration: 0.15)))
                        } else {
                            cards.transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                        }
                    }
                    if !otherCameras.isEmpty { others }
                }
                .padding(.horizontal)
                .animation(.smooth(duration: 0.35), value: brands)
                .id("top")
            }
            .leadingTitle(String(localized: "Cameras"))
            .onChange(of: library.restarts) {
                guard library.tab == .cameras else { return }
                opened = nil
                withAnimation { scroll.scrollTo("top", anchor: .top) }
            }
        }
        .navigationTitle("Cameras")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
            }
            // Without cameras, the screen itself offers them.
            if !brands.isEmpty {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add", systemImage: "plus") { isAdding = true }
                }
            }
        }
        .safeAreaBar(edge: .bottom) { importProgress }
        .animation(.snappy, value: library.notice?.id)
    }

    /// What was picked outside of the app.
    private func run() {
        switch actions.wanted {
        case .camera(let brand):
            opened = nil
            // Already open, or still connecting.
            if path != [brand] { connect(brand) }
        case .cameras: (path, opened) = ([], nil)
        case .add(.files):
            (path, opened) = ([], nil)
            isPickingFiles = true
        case .open(let shared):
            (path, opened) = ([], nil)
            files.start(shared, areShared: true, library: library) { photos in
                // Someone who shares one photo to an editor wants to edit it.
                showImported(photos, edits: photos.count == 1)
            }
        default: return
        }
        actions.wanted = nil
    }

    /// A long import can end while something else is open, which stays.
    private func showImported(_ photos: [String], edits: Bool = false) {
        guard library.tab == .cameras, path.isEmpty, opened == nil, !showsSettings, !isAdding, !isPicking, !isPickingFiles else { return }
        library.show(photos, edits: edits)
    }

    private func open(_ source: ImportSource) {
        if source == .files { isPickingFiles = true } else { isPicking = true }
    }

    /// Before the first camera.
    private var start: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Which camera do you have?").font(.title3.weight(.semibold))
            BrandGrid(add: add) { isAdding = true }
            ActionRow(title: String(localized: "All brands and models"), symbol: "list.bullet") { isAdding = true }
                .background(.background.secondary, in: .rect(cornerRadius: 26))
            Text("No camera with you? Edit the photos you already have.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
            importButtons
        }
    }

    private var cards: some View {
        VStack(spacing: 12) {
            ForEach(brands) { brand in
                BrandCard(
                    brand: brand, gallery: gallery?.brand == brand ? gallery : nil,
                    connect: { connect(brand) }, disconnect: disconnect, open: show
                ) { remove(brand) }
            }
            Label("Join the camera's wifi in Settings first, with any VPN off.", systemImage: "wifi")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
        }
    }

    private var importButtons: some View {
        VStack(spacing: 0) {
            ForEach(ImportSource.allCases, id: \.self) { source in
                if source != ImportSource.allCases.first { Divider().padding(.leading, 56) }
                ActionRow(title: source.rawValue.translated, symbol: source.symbol) { open(source) }
            }
        }
        .background(.background.secondary, in: .rect(cornerRadius: 26))
    }

    /// Imported photos can come from brands that aren't added, or from any other camera.
    private var others: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("In your Library").font(.headline)
            ForEach(otherCameras) { camera in
                Button { show(camera) } label: { OwnedCameraRow(camera: camera, title: camera.name) }.buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 26))
    }

    @ViewBuilder private var importProgress: some View {
        if let progress = files.progress {
            WorkProgress(
                title: "Importing \(progress.done) of \(progress.count)", stopTitle: "Stop importing",
                done: progress.done, count: progress.count, stop: files.cancel
            )
        } else if let notice = library.notice {
            // Removing the last photo of a camera leads here, and can still be undone.
            NoticeBar(notice: notice)
        }
    }

    /// Beside the list, something else can be open already.
    private func show(_ camera: OwnedCamera) { (path, opened) = ([], camera) }

    private func add(_ brand: Brand) { save(brands + [brand]) }
    private func remove(_ brand: Brand) {
        if gallery?.brand == brand { disconnect() }
        save(brands.filter { $0 != brand })
    }
    private func save(_ brands: [Brand]) { chosen = brands.map(\.rawValue).joined(separator: ",") }

    private func disconnect() {
        guard let model = gallery else { return }
        gallery = nil
        Task { await model.disconnect() }
    }

    /// Opens the photos of the camera that is still connected, or connects.
    private func connect(_ brand: Brand) {
        opened = nil
        if gallery?.brand != brand || gallery?.phase != .ready {
            disconnect()
            gallery = GalleryModel(brand: brand)
        }
        path = [brand]
        lastBrand = brand
        if chosen == nil { save(brands) }
    }
}

private struct BrandCard: View {
    @Environment(LibraryModel.self) private var library
    let brand: Brand
    /// Nil unless this brand's camera is in use.
    let gallery: GalleryModel?
    let connect: () -> Void
    let disconnect: () -> Void
    let open: (OwnedCamera) -> Void
    let remove: () -> Void
    @State private var showsHelp = false
    @AppStorage("getsNew") private var getsNew = false

    private var isConnected: Bool { gallery?.phase == .ready }

    private var status: String {
        guard let transfer = gallery?.transfer else { return String(localized: "Connected to \(gallery?.title ?? brand.name)") }
        return String(localized: "Downloading \(transfer.number) of \(transfer.count)")
    }

    private var cameras: [OwnedCamera] { library.cameras.filter { $0.name.hasPrefix("\(brand.name) ") } }

    var body: some View {
        VStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                row(logo: 124)
                // Next to the gallery, on the open iPhone Duo held upright.
                row(logo: 84)
            }
            if isConnected {
                Label(status, systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.green)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(cameras) { camera in
                Button { open(camera) } label: { OwnedCameraRow(camera: camera, title: String(camera.name.dropFirst(brand.name.count + 1))) }.buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 28))
        .sheet(isPresented: $showsHelp) { ConnectionHelp(brand: brand) }
    }

    private func row(logo: Double) -> some View {
        HStack(spacing: 4) {
            BrandLogo(name: brand.name, width: logo, height: logo * 58 / 124)
            Spacer(minLength: 0)
            Group {
                if isConnected {
                    Button("Open gallery", action: connect)
                        .buttonStyle(.glassProminent)
                        .accessibilityLabel("Open \(brand.name) gallery")
                } else {
                    Button("Connect", systemImage: "wifi", action: connect)
                        .buttonStyle(.glass)
                        .accessibilityLabel("Connect to \(brand.name)")
                }
            }
            .font(.subheadline.weight(.semibold))
            .controlSize(.large)
            .lineLimit(1)
            Menu {
                Button("How to connect", systemImage: "questionmark.circle") { showsHelp = true }
                Toggle("Get new photos on connecting", systemImage: "arrow.down.circle", isOn: $getsNew)
                let timings = Timings.shared.text
                if !timings.isEmpty {
                    ShareLink(item: timings) { Label("Send speed report", systemImage: "speedometer") }
                }
                if isConnected { Button("Disconnect", systemImage: "wifi.slash", action: disconnect) }
                Button("Remove \(brand.name)", systemImage: "minus.circle", role: .destructive, action: remove)
            } label: {
                Image(systemName: "ellipsis").font(.title3).foregroundStyle(.secondary).frame(width: 44, height: 44)
            }
            .accessibilityLabel("\(brand.name) options")
        }
    }
}

/// A camera with photos in the Library, with its newest one.
private struct OwnedCameraRow: View {
    let camera: OwnedCamera
    let title: String
    @State private var cover: PHAsset?

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Rectangle().fill(.fill.tertiary)
                if let cover { AssetTile(asset: cover, showsLength: false) }
            }
            .frame(width: 48, height: 48)
            .clipShape(.rect(cornerRadius: 12))
            .accessibilityHidden(true)
            Text(title.translated).font(.body.weight(.medium))
            Spacer()
            Text(countText(camera.count, videos: camera.videos)).foregroundStyle(.secondary).contentTransition(.numericText()).animation(.snappy, value: camera.count)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .task(id: camera.newest) {
            cover = PHAsset.fetchAssets(withLocalIdentifiers: [camera.newest], options: nil).firstObject
        }
    }
}

struct ConnectionHelp: View {
    let brand: Brand
    @Environment(\.dismiss) private var dismiss

    private var steps: [String] {
        let start = switch brand {
        case .fujifilm: String(localized: "On the camera, start WIRELESS COMMUNICATION. To get full-size photos, turn off RESIZE IMAGE FOR SMARTPHONE in its wireless settings.")
        case .nikon: String(localized: "On the camera, open the setup menu and turn on the wifi connection.")
        case .panasonic: String(localized: "On the camera, start a new wifi connection for Remote Shooting & View.")
        }
        return [
            start,
            String(localized: "On this iPhone, open Settings > Wi-Fi and join the camera's network. If iOS says there is no internet, stay connected."),
            String(localized: "Turn off any VPN."),
            String(localized: "Come back here and tap Connect. If the camera asks to allow the connection, accept on the camera."),
        ]
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        Label {
                            Text(step)
                        } icon: {
                            Image(systemName: "\(index + 1).circle.fill").foregroundStyle(.tint)
                        }
                    }
                } footer: {
                    Text("Tested with \(brand.tested.formatted(.list(type: .and))). Other models may work too.")
                }
            }
            .navigationTitle(brand.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
