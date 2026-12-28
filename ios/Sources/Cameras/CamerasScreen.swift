import CameraKit
import Photos
import SwiftUI

struct CamerasScreen: View {
    @Environment(LibraryModel.self) private var library
    @AppStorage("lastCamera") private var lastBrand = Brand.fujifilm
    @State private var path: [Brand] = []
    @State private var gallery: GalleryModel?
    @State private var opened: OwnedCamera?
    @State private var showsIcons = false

    private var brands: [Brand] { [lastBrand] + Brand.allCases.filter { $0 != lastBrand } }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(brands) { brand in
                        BrandCard(brand: brand, connect: { open(brand) }) { opened = $0 }
                    }
                    Label("Join the camera's wifi in Settings first, with any VPN off.", systemImage: "wifi")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                }
                .padding(.horizontal)
            }
            .navigationTitle("Cameras")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("App icon", systemImage: "camera.aperture") { showsIcons = true }
                }
            }
            .sheet(isPresented: $showsIcons) { AppIconPicker() }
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

    private func open(_ brand: Brand) {
        gallery = GalleryModel(brand: brand)
        path = [brand]
        lastBrand = brand
    }
}

private struct BrandCard: View {
    @Environment(LibraryModel.self) private var library
    let brand: Brand
    let connect: () -> Void
    let open: (OwnedCamera) -> Void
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
                Button("How to connect \(brand.name)", systemImage: "questionmark.circle") { showsHelp = true }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
            }
            ForEach(cameras) { camera in
                Button { open(camera) } label: { OwnedCameraRow(camera: camera, brand: brand) }.buttonStyle(.plain)
            }
            Button(action: connect) { Text("Connect").font(.headline).frame(maxWidth: .infinity) }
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
    let brand: Brand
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
            Text(camera.name.dropFirst(brand.name.count + 1)).font(.body.weight(.medium))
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
