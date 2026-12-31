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
        PagedPhotos(ids: shots.map(\.id), current: $current, isRaised: showsInfo) { id in
            if let shot = shots.first(where: { $0.id == id }) {
                ShotPage(model: model, shot: shot, isCurrent: id == current) { showsInfo = true }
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
            rows.append((file.kind.title, file.size.map { Int64($0).formatted(.byteCount(style: .file)) } ?? "Available".translated))
        }
        return rows
    }
}

/// Full-screen pages that only build the photos near the current one.
struct PagedPhotos<Page: View>: View {
    let ids: [String]
    @Binding var current: String?
    /// Leaves the lower half of the screen to the details.
    let isRaised: Bool
    @ViewBuilder let page: (String) -> Page
    @State private var position = ScrollPosition()
    @State private var place = Place(page: 0, width: 0)
    /// False until the current photo is really the one on screen.
    @State private var isPlaced = false
    @State private var hasStarted = false
    @State private var isScrolling = false
    /// Where the title bar ends.
    @State private var top = 0.0

    private struct Place: Equatable {
        let page: Int
        let width: Double
    }

    /// Changes when the photos do, or when something other than a swipe picks another one.
    private struct Wanted: Equatable {
        let ids: [String]
        let isPlaced: Bool
    }

    private var shown: String? { ids.indices.contains(place.page) ? ids[place.page] : nil }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(ids, id: \.self) { id in
                    page(id).containerRelativeFrame([.horizontal, .vertical])
                }
            }
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Place.self) { scroll in
            let width = scroll.containerSize.width
            return Place(page: width > 0 ? Int((scroll.contentOffset.x / width).rounded()) : 0, width: width)
        } action: { _, new in
            place = new
            guard isPlaced, let shown, shown != current else { return }
            // Closing the editor or a longer list can move the photos too, and only a swipe picks another one.
            if isScrolling { current = shown } else { isPlaced = false }
        }
        .onScrollPhaseChange { _, new in
            isScrolling = new != .idle
            // A finger wins over the photo that this still scrolls to.
            if new == .interacting, hasStarted { isPlaced = true }
            if new == .idle, isPlaced, let shown { current = shown }
        }
        .opacity(hasStarted ? 1 : 0)
        .onChange(of: current) { if current != shown { isPlaced = false } }
        .onChange(of: ids) { if current != shown { isPlaced = false } }
        .task(id: Wanted(ids: ids, isPlaced: isPlaced)) { await goToCurrent() }
        .environment(\.raisedTop, isRaised ? top : nil)
        .ignoresSafeArea()
        .background { Color.clear.onGeometryChange(for: Double.self) { $0.safeAreaInsets.top } action: { top = $0 } }
        .background(.background)
    }

    /// Asking a scroll view to start at a photo sometimes leaves it at the first one, so this checks where it is.
    private func goToCurrent() async {
        guard !isPlaced else { return }
        var arrivals = 0
        for attempt in 0... {
            // Another photo can be picked while this still scrolls to the last one, and a new one can still be missing here.
            if place.width > 0, let current, let index = ids.firstIndex(of: current) {
                arrivals = place.page == index ? arrivals + 1 : 0
                // A scroll that was asked for just before can still move it away, so it has to stay there.
                if arrivals == 2 { break }
                // Never the same place twice in a row, since asking for that again does nothing.
                if arrivals == 0 { position.scrollTo(x: Double(index) * place.width + (attempt.isMultiple(of: 2) ? 0 : 0.01)) }
            }
            if attempt == 60 { hasStarted = true }
            try? await Task.sleep(for: .milliseconds(attempt < 60 ? 30 : 300))
            if Task.isCancelled { return }
        }
        isPlaced = true
        hasStarted = true
    }
}

extension EnvironmentValues {
    /// Set while the details cover the lower half: how far down the title bar reaches.
    @Entry var raisedTop: Double?
}

/// Moves a photo up until all of it shows above its details, as in Apple Photos. A tall one gets smaller too.
struct RaisedPhoto: ViewModifier {
    let photo: CGSize?
    @Environment(\.raisedTop) private var top

    func body(content: Content) -> some View {
        content
            .visualEffect { [top, photo] content, view in
                let (scale, up) = Self.place(of: photo, in: view.size, below: top)
                return content.scaleEffect(scale).offset(y: -up)
            }
            .animation(.smooth(duration: 0.4), value: top == nil)
    }

    private nonisolated static func place(of photo: CGSize?, in screen: CGSize, below top: Double?) -> (scale: Double, up: Double) {
        guard let top, let photo, photo.width > 0, photo.height > 0 else { return (1, 0) }
        // The details start a little above the middle.
        let room = screen.height * 0.46 - top - 8
        guard room > 0 else { return (1, 0) }
        let height = min(screen.height, screen.width * photo.height / photo.width)
        return (min(1, room / height), screen.height / 2 - top - room / 2)
    }
}

private struct ShotPage: View {
    let model: GalleryModel
    let shot: Shot
    let isCurrent: Bool
    let showInfo: () -> Void
    @State private var preview: UIImage?
    @State private var isLoading = true
    /// Goes up with "Try again".
    @State private var attempt = 0
    @State private var playsWhenSaved = false
    @State private var playing: SavedVideo?

    struct SavedVideo: Identifiable { let asset: PHAsset; var id: String { asset.localIdentifier } }

    private struct Around: Equatable {
        let isLoading: Bool
        let isBusy: Bool
    }

    var body: some View {
        ZoomableImage(image: preview ?? model.cachedThumbnail(shot), swipedUp: showInfo)
            .accessibilityLabel(shot.name)
            .overlay { if isLoading { PhotoLoader() } }
            .overlay {
                if shot.video != nil, !isLoading {
                    Button(action: play) {
                        Label(model.isSaved(shot) ? "Play" : "Download to play", systemImage: "play.fill").font(.headline)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.extraLarge)
                    .disabled(model.isBusy)
                } else if preview == nil, !isLoading {
                    Button("Try again", systemImage: "arrow.clockwise") { attempt += 1 }
                        .buttonStyle(.glass)
                        .controlSize(.extraLarge)
                }
            }
            .modifier(RaisedPhoto(photo: (preview ?? model.cachedThumbnail(shot))?.size))
            .onChange(of: model.isBusy) { _, isBusy in
                guard !isBusy, playsWhenSaved else { return }
                playsWhenSaved = false
                // Someone who swiped on during the download doesn't want it to start.
                if isCurrent, let saved = model.savedVideo(shot) { playing = SavedVideo(asset: saved) }
            }
            .fullScreenCover(item: $playing) { PlayerScreen(asset: $0.asset) }
            .task(id: attempt) { await load() }
            // Again after a download, which stops both.
            .task(id: Around(isLoading: isLoading, isBusy: model.isBusy)) {
                guard !isLoading, !model.isBusy else { return }
                await model.loadDetails(of: shot)
                await model.prepareNeighbours(of: shot)
            }
    }

    /// Swiping on stops this, and coming back starts it again.
    private func load() async {
        guard preview == nil else { return }
        isLoading = true
        var failures = 0
        while failures < 3 {
            preview = await model.preview(shot)
            if Task.isCancelled { return }
            if preview != nil { break }
            // During a download the connection can drop and come back, which says nothing about this photo.
            if !model.isBusy { failures += 1 }
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
        }
        isLoading = false
    }

    private func play() {
        if let saved = model.savedVideo(shot) { return playing = SavedVideo(asset: saved) }
        playsWhenSaved = true
        model.download([shot], as: .jpeg)
    }
}

/// In the middle of a photo that is still coming. The shadow keeps it visible on a bright one.
struct PhotoLoader: View {
    var body: some View {
        ProgressView().controlSize(.large).tint(.white).shadow(color: .black.opacity(0.6), radius: 5)
    }
}

/// Everything known about a photo or video, on a camera or in the Library.
struct DetailsSheet: View {
    /// Its id in Photos. Photos still on a camera have no posts or notes.
    var photo: String?
    let file: [(name: String, value: String)]
    let details: ShotDetails?

    var body: some View {
        NavigationStack {
            List {
                Section { ForEach(file, id: \.name) { LabeledContent($0.name.translated, value: $0.value) } }
                // How it was taken comes first, and shows without scrolling.
                groups(sections.prefix(1))
                if let photo { RecordSections(photo: photo) }
                groups(sections.dropFirst())
            }
            .textSelection(.enabled)
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    /// Some values are several words from the file, such as "Fired, auto".
    private static func translated(_ value: String) -> String {
        value.components(separatedBy: ", ").map(\.translated).joined(separator: ", ")
    }

    private var sections: [ShotDetails.Section] { details?.sections ?? [] }

    private func groups(_ sections: ArraySlice<ShotDetails.Section>) -> some View {
        ForEach(sections) { section in
            Section(section.title.translated) {
                ForEach(section.rows) { LabeledContent($0.name.translated, value: Self.translated($0.value)) }
            }
        }
    }
}

/// Such as "6000 × 4000, 24 MP".
func sizeText(_ width: Int, _ height: Int) -> String {
    let megapixels = Double(width * height) / 1_000_000
    return "\(width) × \(height), \(megapixels.formatted(.number.precision(.fractionLength(0...1)))) MP"
}

/// Pinch or double-tap to zoom, and swipe up for the details, as in Photos.
struct ZoomableImage: UIViewRepresentable {
    let image: UIImage?
    let swipedUp: () -> Void

    func makeUIView(context: Context) -> ZoomView { ZoomView() }
    func updateUIView(_ view: ZoomView, context: Context) {
        view.show(image)
        view.swipedUp = swipedUp
    }

    final class ZoomView: UIScrollView, UIScrollViewDelegate {
        var swipedUp: () -> Void = {}
        private let imageView = UIImageView()
        private let together = Together()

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
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swipeUp))
            swipe.direction = .up
            swipe.delegate = together
            addGestureRecognizer(swipe)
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

        @objc private func swipeUp() {
            // While zoomed in, this only moves the photo.
            if zoomScale == 1 { swipedUp() }
        }

        @objc private func doubleTap(_ tap: UITapGestureRecognizer) {
            if zoomScale > 1 { return setZoomScale(1, animated: true) }
            let point = tap.location(in: imageView)
            let size = CGSize(width: bounds.width / 3, height: bounds.height / 3)
            zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }

    /// Lets a swipe up be seen while the scroll views look for their own drags.
    private final class Together: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(
            _ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}
