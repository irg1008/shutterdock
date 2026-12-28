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
    @State private var showsIcons = false
    @State private var isAdding = false
    @State private var picksNext = false
    @State private var isPicking = false
    @State private var files = FileImport()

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

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 12) {
                    if brands.isEmpty {
                        Text("Which camera do you have?")
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        BrandGrid(add: add)
                        importButton.padding(.top, 8)
                    } else {
                        ForEach(brands) { brand in
                            BrandCard(brand: brand, connect: { connect(brand) }, open: { opened = $0 }) { remove(brand) }
                        }
                        Label("Join the camera's wifi in Settings first, with any VPN off.", systemImage: "wifi")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                    }
                    if !otherCameras.isEmpty { others }
                }
                .padding(.horizontal)
                .animation(.snappy, value: brands)
            }
            .navigationTitle("Cameras")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("App icon", systemImage: "camera.aperture") { showsIcons = true }
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add", systemImage: "plus") { isAdding = true }
                }
            }
            .safeAreaBar(edge: .bottom) { importProgress }
            .sheet(isPresented: $showsIcons) { AppIconPicker() }
            .sheet(isPresented: $isAdding) {
                // Files can only open once this sheet is gone.
                isPicking = picksNext
                picksNext = false
            } content: {
                AddScreen(added: brands, add: add) { picksNext = true }
            }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: FileImport.types, allowsMultipleSelection: true) {
                switch $0 {
                case .success(let picked): files.start(picked, library: library)
                case .failure(let error): files.message = error.localizedDescription
                }
            }
            .alert("Import", isPresented: Binding { files.message != nil } set: { _ in files.message = nil }) {
                Button("OK") {}
            } message: {
                Text(files.message ?? "")
            }
            .navigationDestination(for: Brand.self) { _ in
                if let gallery { GalleryScreen(model: gallery) }
            }
            .navigationDestination(item: $opened) { CameraPhotos(camera: $0) }
        }
        .onChange(of: path) {
            if path.isEmpty, let model = gallery {
                gallery = nil
                Task { await model.disconnect() }
            }
            if path.isEmpty { library.reload() }
        }
        .task { library.reload() }
    }

    private var importButton: some View {
        Button { isPicking = true } label: {
            Label("Import from an SD card or Files", systemImage: "sdcard")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
    }

    /// Imported photos can come from brands that aren't added, or from any other camera.
    private var others: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("In your Library").font(.headline)
            ForEach(otherCameras) { camera in
                Button { opened = camera } label: { OwnedCameraRow(camera: camera, title: camera.name) }.buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 26))
    }

    @ViewBuilder private var importProgress: some View {
        if let progress = files.progress {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Importing \(progress.done) of \(progress.count)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    ProgressView(value: Double(progress.done), total: Double(progress.count))
                }
                Button("Stop importing", systemImage: "xmark") { files.cancel() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .controlSize(.large)
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .rect(cornerRadius: 30))
            .padding(.horizontal)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func add(_ brand: Brand) { save(brands + [brand]) }
    private func remove(_ brand: Brand) { save(brands.filter { $0 != brand }) }
    private func save(_ brands: [Brand]) { chosen = brands.map(\.rawValue).joined(separator: ",") }

    private func connect(_ brand: Brand) {
        gallery = GalleryModel(brand: brand)
        path = [brand]
        lastBrand = brand
        if chosen == nil { save(brands) }
    }
}

private struct BrandCard: View {
    @Environment(LibraryModel.self) private var library
    let brand: Brand
    let connect: () -> Void
    let open: (OwnedCamera) -> Void
    let remove: () -> Void
    @State private var showsHelp = false

    private var cameras: [OwnedCamera] { library.cameras.filter { $0.name.hasPrefix("\(brand.name) ") } }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: "camera.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 48, height: 48)
                    .background(.tint.opacity(0.15), in: .rect(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 2) {
                    Text(brand.name).font(.headline)
                    Text("Tested with \(brand.tested.formatted(.list(type: .and)))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    Button("How to connect", systemImage: "questionmark.circle") { showsHelp = true }
                    Button("Remove \(brand.name)", systemImage: "minus.circle", role: .destructive, action: remove)
                } label: {
                    Image(systemName: "ellipsis").font(.title3).foregroundStyle(.secondary).frame(width: 44, height: 44)
                }
                .accessibilityLabel("\(brand.name) options")
            }
            ForEach(cameras) { camera in
                Button { open(camera) } label: { OwnedCameraRow(camera: camera, title: String(camera.name.dropFirst(brand.name.count + 1))) }.buttonStyle(.plain)
            }
            Button(action: connect) { Label("Connect by wifi", systemImage: "wifi").font(.headline).frame(maxWidth: .infinity) }
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityLabel("Connect to \(brand.name)")
        }
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 26))
        .sheet(isPresented: $showsHelp) { ConnectionHelp(brand: brand) }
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
            Text(title).font(.body.weight(.medium))
            Spacer()
            Text(countText(camera.count, videos: camera.videos)).foregroundStyle(.secondary)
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
        case .fujifilm: "On the camera, start WIRELESS COMMUNICATION. To get full-size photos, turn off RESIZE IMAGE FOR SMARTPHONE in its wireless settings."
        case .nikon: "On the camera, open the setup menu and turn on the wifi connection."
        case .panasonic: "On the camera, start a new wifi connection for Remote Shooting & View."
        }
        return [
            start,
            "On this iPhone, open Settings > Wi-Fi and join the camera's network. If iOS says there is no internet, stay connected.",
            "Turn off any VPN.",
            "Come back here and tap Connect. If the camera asks to allow the connection, accept on the camera.",
        ]
    }

    var body: some View {
        NavigationStack {
            List(Array(steps.enumerated()), id: \.offset) { index, step in
                Label {
                    Text(step)
                } icon: {
                    Image(systemName: "\(index + 1).circle.fill").foregroundStyle(.tint)
                }
            }
            .navigationTitle(brand.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
