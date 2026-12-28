import Photos
import SwiftUI

/// Picks a size for one or more photos, then hands them to iOS to share.
struct ShareScreen: View {
    let assets: [PHAsset]
    @Environment(SharedLog.self) private var log
    @Environment(\.dismiss) private var dismiss
    @AppStorage("shareSize") private var size = ShareStyle.Size.post
    @AppStorage("shareBorder") private var border = ShareStyle.Border.none
    @AppStorage("shareSettings") private var showsSettings = false
    @State private var photo: UIImage?
    @State private var caption: (title: String, line: String)?
    @State private var working: Int?
    @State private var ready: Ready?
    @State private var problem: String?

    private struct Ready: Identifiable {
        let id = UUID()
        let folder: URL
        let files: [URL]
    }

    private var ids: [String] { assets.map(\.localIdentifier) }
    private var hasPhotos: Bool { assets.contains { $0.mediaType != .video } }
    private var style: ShareStyle {
        ShareStyle(size: size, border: border, showsSettings: showsSettings && border != .none)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    preview.frame(height: 300)
                    if hasPhotos {
                        choices("Size", ShareStyle.Size.allCases, $size)
                        if size != .original {
                            choices("Border", ShareStyle.Border.allCases, $border)
                            if border != .none { Toggle("Show camera and settings", isOn: $showsSettings) }
                        }
                    }
                    history
                }
                .padding(.horizontal)
            }
            .navigationTitle(assets.count == 1 ? "Share" : "Share \(assets.count) items")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
            .safeAreaBar(edge: .bottom) {
                Button(action: share) {
                    Group {
                        if let working {
                            Text(assets.count == 1 ? "Preparing" : "Preparing \(working) of \(assets.count)")
                        } else {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .disabled(working != nil)
                .padding(.horizontal)
                .accessibilityIdentifier("Share now")
            }
        }
        .task {
            guard let first = assets.first else { return }
            photo = await PhotoLibrary.image(of: first, longestSide: 1200)
            caption = await ShareStyle.caption(for: first)
        }
        .sheet(item: $ready) { ready in
            SystemShare(files: ready.files) { app in
                if let app { log.add(ids, app: app) }
                self.ready = nil
                try? FileManager.default.removeItem(at: ready.folder)
                if app != nil { dismiss() }
            }
            .presentationDetents([.medium, .large])
        }
        .alert("Can't share", isPresented: Binding { problem != nil } set: { _ in problem = nil }) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
    }

    @ViewBuilder private var preview: some View {
        if let photo {
            let shown = size.pixels.map {
                ShareStyle.draw(
                    photo, in: CGSize(width: $0.width / 2, height: $0.height / 2), border: border,
                    caption: style.showsSettings ? caption : nil
                )
            } ?? photo
            Image(uiImage: shown).resizable().scaledToFit()
                .clipShape(.rect(cornerRadius: 12))
                .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
                .padding(.vertical, 12)
                .accessibilityLabel("Preview")
        } else {
            ProgressView().frame(maxHeight: .infinity)
        }
    }

    private func choices<Value: RawRepresentable & Hashable>(
        _ name: String, _ values: [Value], _ chosen: Binding<Value>
    ) -> some View where Value.RawValue == String {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.subheadline.weight(.semibold))
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(values, id: \.self) { value in
                        let isOn = chosen.wrappedValue == value
                        Button(value.rawValue) { withAnimation(.snappy) { chosen.wrappedValue = value } }
                            .buttonStyle(.glass)
                            .tint(isOn ? .orange : .primary)
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var history: some View {
        let isShared = ids.allSatisfy { log.entries[$0] != nil }
        return VStack(alignment: .leading, spacing: 6) {
            if assets.count == 1, let text = log.text(for: ids[0]) {
                Label("Shared before", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(.secondary)
            }
            Button(isShared ? "Mark as not shared" : "Mark as already shared") {
                if isShared { log.clear(ids) } else { log.add(ids, app: "Marked by you") }
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func share() {
        working = 1
        Task {
            defer { working = nil }
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
            do {
                let files = try await style.files(for: assets, in: folder) { working = $0 }
                ready = Ready(folder: folder, files: files)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                problem = error.localizedDescription
            }
        }
    }
}

/// The share sheet of iOS, which says which app was chosen.
private struct SystemShare: UIViewControllerRepresentable {
    let files: [URL]
    let finished: (String?) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: files, applicationActivities: nil)
        sheet.completionWithItemsHandler = { activity, isDone, _, _ in
            // Closing one app's window goes back to the list of apps.
            guard isDone || activity == nil else { return }
            finished(isDone ? activity.flatMap(SharedLog.appName) : nil)
        }
        return sheet
    }

    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}
}
