import CameraKit
import Photos
import SwiftUI

/// One photo at a time, with swiping to the next.
struct ViewerScreen: View {
    let model: GalleryModel
    @State private var current: String?
    @State private var showsInfo = false

    init(model: GalleryModel, start: Shot) {
        self.model = model
        _current = State(initialValue: start.id)
    }

    private var shots: [Shot] { model.days.flatMap(\.shots) }
    private var shot: Shot? { shots.first { $0.id == current } }

    var body: some View {
        PagedPhotos(ids: shots.map(\.id), current: $current) { id in
            if let shot = shots.first(where: { $0.id == id }) {
                ShotPage(model: model, shot: shot, isCurrent: id == current)
            }
        }
        .safeAreaInset(edge: .bottom) {
            DownloadBar(model: model, shots: shot.map { [$0] } ?? [])
        }
        .navigationTitle(shot?.date?.formatted(.dateTime.day().month().hour().minute()) ?? shot?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Photo details", systemImage: "info.circle") { showsInfo = true }
        }
        .toolbarVisibility(.hidden, for: .tabBar)
        .sheet(isPresented: $showsInfo) {
            if let shot { DetailsSheet(file: rows(of: shot), details: model.details[shot.id]) }
        }
    }

    private func rows(of shot: Shot) -> [(name: String, value: String)] {
        var rows = [(name: "Name", value: shot.name)]
        if let date = shot.date { rows.append(("Taken", date.formatted(date: .long, time: .shortened))) }
        if let width = shot.width, let height = shot.height { rows.append(("Dimensions", sizeText(width, height))) }
        for file in shot.files(for: .both) {
            rows.append((file.kind.title, file.size.map { Int64($0).formatted(.byteCount(style: .file)) } ?? "Available"))
        }
        return rows
    }
}

/// Full-screen pages that only build the photos near the current one.
struct PagedPhotos<Page: View>: View {
    let ids: [String]
    @Binding var current: String?
    @ViewBuilder let page: (String) -> Page

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(ids, id: \.self) { id in
                    page(id).containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $current)
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
        .background(.background)
    }
}

private struct ShotPage: View {
    let model: GalleryModel
    let shot: Shot
    let isCurrent: Bool
    @State private var preview: UIImage?
    @State private var isLoading = true
    @State private var playsWhenSaved = false
    @State private var video: PHAsset?
    @State private var isPlaying = false

    var body: some View {
        ZoomableImage(image: preview ?? model.cachedThumbnail(shot))
            .accessibilityLabel(shot.name)
            .overlay { if isLoading { ProgressView().controlSize(.large).tint(.white).padding(16).glassEffect() } }
            .overlay {
                if shot.video != nil, !isLoading {
                    Button(action: play) {
                        Label(model.isSaved(shot) ? "Play" : "Download to play", systemImage: "play.fill").font(.headline)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.extraLarge)
                    .disabled(model.isBusy)
                }
            }
            .onChange(of: model.isBusy) { _, isBusy in
                guard !isBusy, playsWhenSaved else { return }
                playsWhenSaved = false
                // Someone who swiped on during the download doesn't want it to start.
                if isCurrent, let saved = model.savedVideo(shot) { show(saved) }
            }
            .fullScreenCover(isPresented: $isPlaying) { if let video { PlayerScreen(asset: video) } }
            .task {
                preview = await model.preview(shot)
                isLoading = false
                await model.loadDetails(of: shot)
                await model.prepareNeighbours(of: shot)
            }
    }

    private func play() {
        if let saved = model.savedVideo(shot) { return show(saved) }
        playsWhenSaved = true
        model.download([shot], as: .jpeg)
    }

    private func show(_ saved: PHAsset) {
        video = saved
        isPlaying = true
    }
}

/// Shutter speed, aperture, ISO and focal length, with the camera and lens below. A tap opens everything else.
struct ExposureLine: View {
    let details: ShotDetails
    let open: () -> Void

    var body: some View {
        Button(action: open) { text }
            .buttonStyle(.plain)
            .accessibilityHint("Shows all details")
    }

    private var text: some View {
        VStack(spacing: 2) {
            if !details.summary.isEmpty {
                Text(details.summary.joined(separator: "   ")).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            Text([details.camera, details.lens].compactMap(\.self).joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal)
        .accessibilityElement(children: .combine)
    }
}

/// Everything known about a photo or video, on a camera or in the Library.
struct DetailsSheet: View {
    let file: [(name: String, value: String)]
    let details: ShotDetails?

    var body: some View {
        NavigationStack {
            List {
                Section { ForEach(file, id: \.name) { LabeledContent($0.name, value: $0.value) } }
                ForEach(details?.sections ?? []) { section in
                    Section(section.title) {
                        ForEach(section.rows) { LabeledContent($0.name, value: $0.value) }
                    }
                }
            }
            .textSelection(.enabled)
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

/// Such as "6000 × 4000, 24 MP".
func sizeText(_ width: Int, _ height: Int) -> String {
    let megapixels = Double(width * height) / 1_000_000
    return "\(width) × \(height), \(megapixels.formatted(.number.precision(.fractionLength(0...1)))) MP"
}

/// Pinch or double-tap to zoom, as in Photos.
struct ZoomableImage: UIViewRepresentable {
    let image: UIImage?

    func makeUIView(context: Context) -> ZoomView { ZoomView() }
    func updateUIView(_ view: ZoomView, context: Context) { view.show(image) }

    final class ZoomView: UIScrollView, UIScrollViewDelegate {
        private let imageView = UIImageView()

        init() {
            super.init(frame: .zero)
            delegate = self
            maximumZoomScale = 6
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            imageView.contentMode = .scaleAspectFit
            addSubview(imageView)
            let tap = UITapGestureRecognizer(target: self, action: #selector(doubleTap))
            tap.numberOfTapsRequired = 2
            addGestureRecognizer(tap)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

        func show(_ image: UIImage?) {
            if imageView.image !== image { imageView.image = image }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // Only while not zoomed, or this would undo the zoom.
            if zoomScale == 1, imageView.frame.size != bounds.size {
                imageView.frame = CGRect(origin: .zero, size: bounds.size)
                contentSize = bounds.size
            }
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        @objc private func doubleTap(_ tap: UITapGestureRecognizer) {
            if zoomScale > 1 { return setZoomScale(1, animated: true) }
            let point = tap.location(in: imageView)
            let size = CGSize(width: bounds.width / 3, height: bounds.height / 3)
            zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}
