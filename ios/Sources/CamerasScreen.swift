import CameraKit
import SwiftUI

struct CamerasScreen: View {
    @AppStorage("lastCamera") private var lastCamera = CameraID.x30
    @State private var path: [CameraID] = []
    @State private var gallery: GalleryModel?
    @State private var showsIcons = false

    private var cameras: [CameraID] { [lastCamera] + CameraID.allCases.filter { $0 != lastCamera } }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(cameras) { camera in
                        CameraCard(camera: camera, isMain: camera == lastCamera) { open(camera) }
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
            .navigationDestination(for: CameraID.self) { _ in
                if let gallery { GalleryScreen(model: gallery) }
            }
        }
        .onChange(of: path) {
            if path.isEmpty, let model = gallery {
                gallery = nil
                Task { await model.disconnect() }
            }
        }
    }

    private func open(_ camera: CameraID) {
        gallery = GalleryModel(camera: camera)
        path = [camera]
        lastCamera = camera
    }
}

private struct CameraCard: View {
    let camera: CameraID
    let isMain: Bool
    let connect: () -> Void
    @State private var showsHelp = false

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: "camera.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 48, height: 48)
                    .background(.tint.opacity(0.15), in: .rect(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 2) {
                    Text(camera.name).font(.headline)
                    Text(camera.sendsRAW ? "JPEG and RAW" : "JPEG").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button("How to connect the \(camera.name)", systemImage: "questionmark.circle") { showsHelp = true }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
            }
            if isMain {
                connectButton.buttonStyle(.glassProminent)
            } else {
                connectButton.buttonStyle(.glass)
            }
        }
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 26))
        .sheet(isPresented: $showsHelp) { ConnectionHelp(camera: camera) }
    }

    private var connectButton: some View {
        Button(action: connect) { Text("Connect").font(.headline).frame(maxWidth: .infinity) }
            .controlSize(.large)
            .accessibilityLabel("Connect to \(camera.name)")
    }
}

struct ConnectionHelp: View {
    let camera: CameraID
    @Environment(\.dismiss) private var dismiss

    private var steps: [String] {
        let start = switch camera {
        case .x30: "On the X30, start WIRELESS COMMUNICATION. To get full-size photos, turn off RESIZE IMAGE FOR SMARTPHONE in its wireless settings."
        case .d5300: "On the D5300, open the setup menu and turn on the wifi connection."
        case .gx8: "On the GX8, start a new wifi connection for Remote Shooting & View."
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
            .navigationTitle(camera.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
