import CameraKit
import Photos
import SwiftUI

/// One photo at a time, with swiping to the next.
struct ViewerScreen: View {
    let model: GalleryModel
    @State private var current: String?
    @State private var showsInfo = false
    private let start: Shot
    /// Next to the grid, whose bar has the buttons.
    private let isBeside: Bool

    init(model: GalleryModel, start: Shot, isBeside: Bool = false) {
        (self.model, self.start, self.isBeside) = (model, start, isBeside)
        _current = State(initialValue: start.id)
    }

    private var shots: [Shot] { model.days.flatMap(\.shots) }
    private var shot: Shot? { shots.first { $0.id == current } }

    var body: some View {
        if isBeside {
            pages.toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close photo", systemImage: "sidebar.right") { model.opened = nil } }
                ToolbarItem(placement: .topBarTrailing) { details }
            }
        } else {
            pages
                .navigationTitle(shot?.date?.formatted(.dateTime.day().month().hour().minute()) ?? shot?.name ?? "")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { details }
                .toolbarVisibility(.hidden, for: .tabBar)
        }
    }

    private var details: some View {
        Button("Photo details", systemImage: "info.circle") { showsInfo.toggle() }
    }

    private var pages: some View {
        PagedPhotos(ids: shots.map(\.id), current: $current, showsDetails: $showsInfo) { id in
            if let shot = shots.first(where: { $0.id == id }) {
                ShotPage(model: model, shot: shot, isCurrent: id == current)
            }
        } details: {
            if let shot { PhotoDetails(file: rows(of: shot), details: model.details[shot.id]) }
        }
        .safeAreaInset(edge: .bottom) {
            // Beside the grid, a download and its message show there.
            if !isBeside || model.transfer == nil && model.listed == nil && model.notice == nil && !model.isSelecting {
                DownloadBar(model: model, shots: shot.map { [$0] } ?? [])
            }
        }
        // The open photo is the one to go on with when the phone is folded or opened.
        .onChange(of: current) { if let shot { model.opened = shot } }
        .onChange(of: start.id) { current = start.id }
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

/// Full-screen pages that only build the photos near the current one. The details of the current one follow below, on the same long page.
struct PagedPhotos<Page: View, Details: View>: View {
    let ids: [String]
    @Binding var current: String?
    @Binding var showsDetails: Bool
    @ViewBuilder let page: (String) -> Page
    @ViewBuilder let details: () -> Details
    @State private var pull = ScrollPosition()
    /// Also while a finger is still pulling them up.
    @State private var seesDetails = false
    @State private var isOpen = false
    @State private var isZoomed = false
    @State private var position = ScrollPosition()
    @State private var place = Place(page: 0, width: 0)
    /// False until the current photo is really the one on screen.
    @State private var isPlaced = false
    @State private var hasStarted = false
    @State private var isScrolling = false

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
        GeometryReader { screen in
            let height = screen.size.height + screen.safeAreaInsets.top + screen.safeAreaInsets.bottom
            let open = (height * 0.54).rounded()
            ScrollView {
                VStack(spacing: 0) {
                    photos
                        .frame(height: height)
                        .environment(\.photoPlace, PhotoPlace(top: screen.safeAreaInsets.top, detailsTop: height - open))
                        .environment(\.isPhotoZoomed, $isZoomed)
                        .environment(\.isScrollEnabled, true)
                    DetailsPanel { if seesDetails { details() } }
                        .padding(.bottom, screen.safeAreaInsets.bottom)
                        .frame(minHeight: open, alignment: .top)
                        .background(Color(.systemGroupedBackground))
                        // VoiceOver opens them with the button.
                        .accessibilityHidden(!seesDetails)
                }
            }
            .scrollPosition($pull)
            .scrollTargetBehavior(DetailsStops(open: open))
            .scrollIndicators(.hidden)
            // A finger moves a zoomed photo and nothing else.
            .scrollDisabled(isZoomed)
            .onScrollGeometryChange(for: [Bool].self) { [$0.contentOffset.y > 1, $0.contentOffset.y > open / 2] } action: { _, new in
                seesDetails = new[0]
                guard isOpen != new[1] else { return }
                (isOpen, showsDetails) = (new[1], new[1])
            }
            .onChange(of: showsDetails) {
                if showsDetails != isOpen { withAnimation(.smooth(duration: 0.4)) { pull.scrollTo(y: showsDetails ? open : 0) } }
            }
            .onChange(of: isZoomed) { if isZoomed { showsDetails = false } }
            .onChange(of: current) { isZoomed = false }
            .ignoresSafeArea()
        }
        .background(.background)
    }

    private var photos: some View {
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

/// Where a photo goes while its details come up.
struct PhotoPlace: Equatable {
    /// How far down the title bar reaches.
    var top = 0.0
    /// Where the details start once they are open.
    var detailsTop = 0.0
}

extension EnvironmentValues {
    @Entry var photoPlace = PhotoPlace()
    @Entry var isPhotoZoomed = Binding.constant(false)
}

/// Pushes a photo up with the finger as its details come from below, as in Apple Photos. It keeps its size:
/// a tall one goes under the title bar, and a wide one ends in the middle of the room above the details.
struct PushedPhoto: ViewModifier {
    let photo: CGSize?
    @Environment(\.photoPlace) private var place

    func body(content: Content) -> some View {
        content.visualEffect { [photo, place] content, view in
            let pulled = -view.frame(in: .scrollView(axis: .vertical)).minY
            // The page itself moves as far as the finger, and most photos less.
            return content.offset(y: pulled - Self.push(photo, in: view.size, pulled: pulled, place: place))
        }
    }

    private nonisolated static func push(_ photo: CGSize?, in screen: CGSize, pulled: Double, place: PhotoPlace) -> Double {
        let open = screen.height - place.detailsTop
        guard pulled > 0, open > 0, let photo, photo.width > 0, photo.height > 0 else { return pulled }
        let height = min(screen.height, screen.width * photo.height / photo.width)
        let room = place.detailsTop - place.top
        let whole = height < room ? screen.height / 2 - place.top - room / 2 : (screen.height + height) / 2 - place.detailsTop
        return pulled < open ? whole * pulled / open : whole + pulled - open
    }
}

/// Lets go of the photo with its details closed or half open. Further down they scroll freely.
private struct DetailsStops: ScrollTargetBehavior {
    let open: Double

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let y = target.rect.minY
        guard y < open else { return }
        // A flick decides by its direction, and a slow finger by where it stops.
        let enough = context.velocity.dy > 0 ? 0.15 : context.velocity.dy < 0 ? 0.85 : 0.5
        target.rect.origin.y = y > open * enough ? open : 0
    }
}

private struct ShotPage: View {
    let model: GalleryModel
    let shot: Shot
    let isCurrent: Bool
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
        ZoomableImage(image: preview ?? model.cachedThumbnail(shot))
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
            .modifier(PushedPhoto(photo: (preview ?? model.cachedThumbnail(shot))?.size))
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
struct PhotoDetails: View {
    /// Its id in Photos. Photos still on a camera have no posts or notes.
    var photo: String?
    let file: [(name: String, value: String)]
    let details: ShotDetails?

    var body: some View {
        Section { ForEach(file, id: \.name) { LabeledContent($0.name.translated, value: $0.value) } }
        // How it was taken comes first, and shows without scrolling.
        groups(sections.prefix(1))
        if let photo { RecordSections(photo: photo) }
        groups(sections.dropFirst())
    }

    /// Some values are several words from the file, such as "Yes, auto".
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

/// Looks like a list, which can't be part of a longer page.
private struct DetailsPanel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Capsule().fill(.tertiary).frame(width: 36, height: 5).frame(maxWidth: .infinity).padding(.bottom, -8)
            Group(sections: content) { sections in
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        if !section.header.isEmpty {
                            section.header.font(.headline).foregroundStyle(.secondary).padding(.horizontal, 16)
                        }
                        VStack(spacing: 0) {
                            ForEach(section.content) { row in
                                if row.id != section.content.first?.id { Divider().padding(.leading, 16) }
                                row
                                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                            }
                        }
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
                    }
                }
            }
        }
        .labeledContentStyle(DetailRow())
        .textSelection(.enabled)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("Details")
    }
}

private struct DetailRow: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            configuration.label
            // Not a spacer, which on iOS 27 takes width that the value needs.
            configuration.content.foregroundStyle(.secondary).multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
        }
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
    func updateUIView(_ view: ZoomView, context: Context) {
        view.show(image)
        let isZoomed = context.environment.isPhotoZoomed
        view.zoomed = { isZoomed.wrappedValue = $0 }
    }

    final class ZoomView: UIScrollView, UIScrollViewDelegate {
        var zoomed: (Bool) -> Void = { _ in }
        private var wasZoomed = false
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
            guard imageView.image !== image else { return }
            imageView.image = image
            holdPhoto()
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

        /// A zoomed photo moves up to its edges, not into the empty room around it.
        private func holdPhoto() {
            let spare = ZoomRoom.spare(photo: imageView.image?.size ?? .zero, screen: bounds.size, zoom: zoomScale)
            contentInset = UIEdgeInsets(top: -spare.height, left: -spare.width, bottom: -spare.height, right: -spare.width)
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            holdPhoto()
            guard wasZoomed != (zoomScale > 1) else { return }
            wasZoomed.toggle()
            zoomed(wasZoomed)
        }

        @objc private func doubleTap(_ tap: UITapGestureRecognizer) {
            if zoomScale > 1 { return setZoomScale(1, animated: true) }
            let point = tap.location(in: imageView)
            let size = CGSize(width: bounds.width / 3, height: bounds.height / 3)
            // Near an edge, or on the empty room beside the photo, it goes as far as a finger could move it.
            let spare = ZoomRoom.spare(photo: imageView.image?.size ?? .zero, screen: bounds.size, zoom: 3)
            func held(_ place: Double, _ length: Double, _ spare: Double) -> Double { min(max(place - length / 6, spare / 3), (length * 2 - spare) / 3) }
            let corner = CGPoint(x: held(point.x, bounds.width, spare.width), y: held(point.y, bounds.height, spare.height))
            zoom(to: CGRect(origin: corner, size: size), animated: true)
        }
    }
}
