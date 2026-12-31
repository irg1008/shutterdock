import Photos
import PostKit
import SwiftUI

/// Shows what is about to leave the app, then hands it to iOS to share.
struct ShareScreen: View {
    let assets: [PHAsset]
    /// Nil where the editor can't be opened.
    let edit: (() -> Void)?
    let shared: (LinkOffer.Sent) -> Void
    @Environment(PhotoLog.self) private var log
    @Environment(\.dismiss) private var dismiss
    @AppStorage("shareQuality") private var size = ShareStyle.Size.full
    /// Never remembered, so that nobody shares where they live by accident.
    @State private var includesLocation = false
    @State private var bytes: [ShareStyle.Size: Int] = [:]
    @State private var working: Int?
    @State private var ready: Ready?
    @State private var problem: String?
    @State private var isPosting = false
    @State private var isWriting = false
    @State private var isDescribing = false

    private struct Ready: Identifiable {
        let id = UUID()
        let folder: URL
        let files: [URL]
    }

    init(assets: [PHAsset], edit: (() -> Void)?, shared: @escaping (LinkOffer.Sent) -> Void) {
        self.assets = PhotoLibrary.latest(assets)
        self.edit = edit
        self.shared = shared
    }

    /// More would take too long, so the rest is estimated from these.
    private static let measured = 4

    private var ids: [String] { assets.map(\.localIdentifier) }
    private var videos: Int { assets.count { $0.mediaType == .video } }
    private var title: String { assets.count == 1 ? String(localized: "Share") : String(localized: "Share \(countText(assets.count, videos: videos))") }
    private var subtitle: String {
        guard videos == 0 else { return videos == assets.count ? String(localized: "Original quality") : String(localized: "Videos in original quality") }
        return bytes[size].map { "JPEG, " + sizeText($0) } ?? "JPEG"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                previews
                options
                Button(action: share) {
                    Group {
                        if let working {
                            Text(assets.count == 1 ? "Preparing" : "Preparing \(working) of \(assets.count)")
                        } else {
                            Label(title, systemImage: "square.and.arrow.up")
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
            .padding(.top, 16)
            .padding(.bottom, 8)
            .navigationTitle(title)
            .navigationSubtitle(subtitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu("More", systemImage: "ellipsis") {
                        if let edit {
                            Button("Edit first", systemImage: "slider.horizontal.3") {
                                dismiss()
                                edit()
                            }
                        }
                        Button("Add post", systemImage: "link") { isPosting = true }
                        if assets.count == 1 {
                            Button(log.note(for: ids[0]) == nil ? "Write a note" : "Edit note", systemImage: "square.and.pencil") { isWriting = true }
                        }
                    }
                }
            }
        }
        .presentationDetents([.height(videos < assets.count ? 640 : 580), .large])
        .presentationDragIndicator(.visible)
        .task { await measure() }
        .sheet(isPresented: $isPosting) { PostScreen(photos: ids) }
        .sheet(isPresented: $isDescribing) { DescriptionScreen(photos: ids) }
        .sheet(isPresented: $isWriting) { NoteScreen(photo: ids[0]) }
        .sheet(item: $ready) { ready in
            SystemShare(files: ready.files, description: log.description(for: ids)) { app in
                self.ready = nil
                try? FileManager.default.removeItem(at: ready.folder)
                guard let app else { return }
                let post = Post(app: app)
                log.save(post, for: ids)
                dismiss()
                if post.network != nil { shared(LinkOffer.Sent(post: post, photos: ids)) }
            }
            .presentationDetents([.medium, .large])
        }
        .alert("Can't share", isPresented: Binding { problem != nil } set: { _ in problem = nil }) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
    }

    @ViewBuilder private var previews: some View {
        if assets.count == 1 {
            SharePreview(asset: assets[0]).padding(.horizontal).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) { ForEach(assets, id: \.localIdentifier) { SharePreview(asset: $0) } }.padding(.horizontal)
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: .infinity)
        }
    }

    private var options: some View {
        VStack(spacing: 0) {
            describing
            if videos < assets.count {
                Divider()
                photoOptions
            }
        }
        .padding(.horizontal, 16)
        .background(.background.secondary, in: .rect(cornerRadius: 24))
        .padding(.horizontal)
    }

    private var describing: some View {
        Button { isDescribing = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "text.bubble").foregroundStyle(.secondary).frame(width: 24)
                if let description = log.description(for: ids) {
                    VStack(alignment: .leading, spacing: 1) {
                        // Only a version for one network can leave the main text empty.
                        Text(verbatim: description.text.isEmpty ? description[description.networks.first] : description.text).lineLimit(1)
                        Text("Copied when you share, ready to paste").font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Write a description")
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(minHeight: 50)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("Description")
    }

    private var photoOptions: some View {
        VStack(spacing: 0) {
            Menu {
                ForEach(ShareStyle.Size.allCases, id: \.self) { item in
                    Toggle(isOn: Binding { size == item } set: { _ in size = item }) {
                        Text(item.rawValue.translated)
                        Text(description(of: item))
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").foregroundStyle(.secondary).frame(width: 24)
                    Text("Size")
                    Spacer()
                    Text(size.rawValue.translated).foregroundStyle(.secondary)
                    Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(minHeight: 50)
                .contentShape(.rect)
            }
            .tint(.primary)
            .accessibilityLabel("Size, \(size.rawValue.translated)")
            Divider()
            Toggle(isOn: $includesLocation) {
                HStack(spacing: 12) {
                    Image(systemName: "mappin.and.ellipse").foregroundStyle(.secondary).frame(width: 24)
                    Text("Include location")
                }
            }
            .frame(minHeight: 50)
        }
    }

    /// Such as "2048 × 1536, 1.1 MB".
    private func description(of size: ShareStyle.Size) -> String {
        var parts: [String] = []
        if assets.count == 1 {
            let pixels = ShareStyle(size: size).pixels(of: assets[0])
            parts.append("\(Int(pixels.width)) × \(Int(pixels.height))")
        } else if let width = size.width {
            parts.append(String(localized: "\(Int(width)) wide"))
        } else {
            parts.append(String(localized: "Original"))
        }
        if videos == 0, let bytes = bytes[size] { parts.append(sizeText(bytes)) }
        return parts.joined(separator: ", ")
    }

    private func sizeText(_ bytes: Int) -> String {
        let size = bytes.formatted(.byteCount(style: .file))
        return assets.count > Self.measured ? String(localized: "about \(size)") : size
    }

    /// Makes the files once to see how large they get.
    private func measure() async {
        guard videos == 0 else { return }
        let some = Array(assets.prefix(Self.measured))
        for size in [size] + ShareStyle.Size.allCases.filter({ $0 != size }) {
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            guard let files = try? await ShareStyle(size: size).files(for: some, in: folder), !Task.isCancelled else { return }
            let total = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
            bytes[size] = total * assets.count / max(1, some.count)
        }
    }

    private func share() {
        working = 1
        Task {
            defer { working = nil }
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
            do {
                let style = ShareStyle(size: size, includesLocation: includesLocation)
                let files = try await style.files(for: assets, in: folder) { working = $0 }
                ready = Ready(folder: folder, files: files)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                problem = error.localizedDescription
            }
        }
    }
}

private struct SharePreview: View {
    let asset: PHAsset
    @State private var image: UIImage?

    var body: some View {
        // Keeps its place while the picture loads.
        Color(.secondarySystemBackground)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .aspectRatio(CGFloat(max(1, asset.pixelWidth)) / CGFloat(max(1, asset.pixelHeight)), contentMode: .fit)
            .clipShape(.rect(cornerRadius: 18))
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel("Preview")
            .task { image = await PhotoLibrary.image(of: asset, longestSide: 1200) }
    }
}

/// The share sheet of iOS, which says which app was chosen.
private struct SystemShare: UIViewControllerRepresentable {
    let files: [URL]
    let description: PostKit.Description?
    let finished: (String?) -> Void

    private var items: [Any] {
        guard let first = files.first, let description else { return files }
        return [DescribedFile(first, description)] + files.dropFirst()
    }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.completionWithItemsHandler = { activity, isDone, _, _ in
            // Closing one app's window goes back to the list of apps.
            guard isDone || activity == nil else { return }
            finished(isDone ? activity.flatMap(PhotoLog.appName) : nil)
        }
        return sheet
    }

    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}
}

/// Instagram and others take no text along with a photo. So the text is copied as soon as an app is chosen, in its version.
private final class DescribedFile: NSObject, UIActivityItemSource {
    let file: URL
    let description: PostKit.Description

    init(_ file: URL, _ description: PostKit.Description) {
        self.file = file
        self.description = description
    }

    func activityViewControllerPlaceholderItem(_ sheet: UIActivityViewController) -> Any { file }

    func activityViewController(_ sheet: UIActivityViewController, itemForActivityType activity: UIActivity.ActivityType?) -> Any? {
        // Saving, printing or copying the photo itself needs no text.
        if let app = activity.flatMap(PhotoLog.appName), activity != .airDrop {
            let text = description[Network(rawValue: app)]
            if !text.isEmpty { UIPasteboard.general.string = text }
        }
        return file
    }
}
