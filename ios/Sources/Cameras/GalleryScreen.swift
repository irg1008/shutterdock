import CameraKit
import SwiftUI

struct GalleryScreen: View {
    @Bindable var model: GalleryModel
    @Environment(\.isWide) private var isWide
    @State private var half = 0.0
    @AppStorage("getsNew") private var getsNew = false
    @AppStorage("format") private var format = DownloadFormat.jpeg
    @State private var touch = GridTouch()
    @Namespace private var zoom

    var body: some View {
        Group {
            switch model.phase {
            case .connecting(let text): connecting(text)
            case .checkCamera: checkCamera
            case .failed(let text): failed(text)
            case .ready: photos
            }
        }
        .navigationTitle(model.isSelecting ? selectionTitle : model.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(isWide ? .automatic : .hidden, for: .tabBar)
        .toolbar { toolbar }
        // With room for both, the photo is beside the others instead.
        .navigationDestination(item: Binding { isWide ? nil : model.opened } set: { if !isWide { model.opened = $0 } }) { shot in
            ViewerScreen(model: model, start: shot).navigationTransition(.zoom(sourceID: shot.id, in: zoom))
        }
        .sensoryFeedback(.warning, trigger: model.phase) { _, new in new == .checkCamera }
        .sensoryFeedback(.selection, trigger: model.selection) { _, _ in model.isSelecting }
        .task { await connect() }
    }

    private func connect() async {
        if await model.connect(), getsNew { model.downloadNew(as: format) }
    }

    private var selectionTitle: String {
        model.selection.isEmpty ? String(localized: "Select photos") : String(localized: "\(model.selection.count) selected")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if model.phase == .ready {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Filter", systemImage: model.filter == .all
                    ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                    Picker("Filter", selection: $model.filter) {
                        ForEach(GalleryModel.Filter.allCases.filter { $0 != .raw || model.brand.sendsRAW }, id: \.self) {
                            Text($0.rawValue.translated)
                        }
                    }
                    PerRowPicker()
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button { withAnimation { model.isSelecting.toggle() } } label: {
                    model.isSelecting ? NamedLabel(name: "Cancel", symbol: "xmark") : NamedLabel(name: "Select", symbol: "checkmark.circle")
                }
                    .disabled(model.isBusy)
            }
        }
    }

    private func connecting(_ text: String) -> some View {
        VStack(spacing: 20) {
            ProgressView().controlSize(.large)
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .padding(40)
        .frame(maxHeight: .infinity)
    }

    private var checkCamera: some View {
        ContentUnavailableView {
            Label { Text("Check your camera") } icon: {
                Image(systemName: "camera.fill").foregroundStyle(.tint).symbolEffect(.pulse)
            }
        } description: {
            Text("If the camera asks to allow this connection, accept it on the camera.")
        } actions: {
            ProgressView()
        }
    }

    private func failed(_ text: String) -> some View {
        ContentUnavailableView {
            Label("Not connected", systemImage: "wifi.exclamationmark")
        } description: {
            Text(text)
        } actions: {
            Button { Task { await connect() } } label: { Text("Try again").padding(.horizontal) }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
        }
    }

    private var photos: some View {
        HStack(spacing: 0) {
            grid
            if isWide, let shot = model.opened {
                ViewerScreen(model: model, start: shot, isBeside: true)
                    .frame(width: half)
                    .clipped()
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onGeometryChange(for: Double.self) { (($0.size.width + $0.safeAreaInsets.leading + $0.safeAreaInsets.trailing) / 2 - $0.safeAreaInsets.trailing).rounded() } action: { half = $0 }
        .animation(.snappy, value: model.opened == nil)
    }

    private var grid: some View {
        ScrollView {
            PhotoGrid(
                groups: model.days.map { GridGroup(id: $0.title, title: $0.title, items: $0.shots) }, touch: touch, name: \.id,
                label: { day, _ in day.title }, selection: model.isSelecting && !model.isBusy ? $model.selection : nil,
                image: model.cachedThumbnail, load: model.thumbnail
            ) { shot in
                Button { tap(shot) } label: {
                    ShotTile(model: model, shot: shot)
                        .overlay { if isWide, model.opened?.id == shot.id { Rectangle().strokeBorder(.orange, lineWidth: 3) } }
                        .matchedTransitionSource(id: shot.id, in: zoom)
                }
                .buttonStyle(.plain)
                .contextMenu { selectButton(shot) } preview: { ShotPeek(model: model, shot: shot) }
            }
            if model.reachedEnd {
                if model.days.isEmpty {
                    ContentUnavailableView("No photos here", systemImage: "photo", description: Text(
                        model.filter == .all ? "The camera listed no photos." : "Nothing matches this filter."
                    ))
                }
            } else {
                // Runs again after each page while it stays on screen.
                ProgressView().padding(30).task(id: model.shots.count) { await model.loadMore() }
            }
        }
        .pinchesPhotos(touch)
        .safeAreaBar(edge: .bottom) {
            DownloadBar(model: model, shots: model.selectedShots, offersNew: !model.isSelecting)
        }
    }

    private func selectButton(_ shot: Shot) -> some View {
        let isSelected = model.selection.contains(shot.id)
        let noun = (shot.video == nil ? "photo" : "video").translated
        return Button(isSelected ? "Deselect \(noun)" : "Select \(noun)", systemImage: isSelected ? "circle" : "checkmark.circle") {
            withAnimation { model.isSelecting = true }
            model.toggle(shot)
        }
        .disabled(model.isBusy)
    }

    private func tap(_ shot: Shot) {
        if touch.ignoresTaps { return }
        if model.isSelecting { model.toggle(shot) } else { model.opened = shot }
    }
}

/// The title above a group of photos, with a button to select them all.
struct GridHeader: View {
    let title: String
    /// Nil while not selecting.
    let isAllSelected: Bool?
    let toggle: () -> Void

    var body: some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            if let isAllSelected {
                Button(isAllSelected ? "Deselect" : "Select all", action: toggle).font(.subheadline)
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal)
    }
}

private struct ShotTile: View {
    let model: GalleryModel
    let shot: Shot
    @State private var image: UIImage?

    private var isSelected: Bool { model.selection.contains(shot.id) }

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = image ?? model.cachedThumbnail(shot) {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .overlay(alignment: .topLeading) {
                if shot.raw != nil { rawBadge } else if shot.video != nil { VideoBadge(text: "Video".translated) }
            }
            .overlay(alignment: .bottomLeading) {
                ZStack { if model.downloaded.contains(shot.id) { savedBadge.transition(.scale.combined(with: .opacity)) } }
                    .animation(.bouncy, value: model.downloaded.contains(shot.id))
            }
            .ticked(model.isSelecting && isSelected)
            .contentShape(.rect)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .task { image = await model.thumbnail(shot) }
    }

    private var label: String {
        var parts = [shot.name]
        if let date = shot.date { parts.append(date.formatted(date: .abbreviated, time: .shortened)) }
        if shot.raw != nil { parts.append("RAW") }
        if shot.video != nil { parts.append("video") }
        if model.downloaded.contains(shot.id) { parts.append("downloaded") }
        return parts.joined(separator: ", ")
    }

    private var rawBadge: some View {
        Text(shot.jpeg == nil ? "RAW" : "RAW+JPG")
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(.black.opacity(0.55), in: .capsule)
            .padding(5)
    }

    private var savedBadge: some View {
        Image(systemName: "arrow.down.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, .black.opacity(0.55))
            .padding(5)
    }
}

struct VideoBadge: View {
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "play.fill").imageScale(.small)
            Text(text)
        }
        .font(.caption2.bold())
        .foregroundStyle(.white)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(.black.opacity(0.55), in: .capsule)
        .padding(5)
    }
}

/// The larger photo shown by a long press, which leaves the selection alone.
private struct ShotPeek: View {
    let model: GalleryModel
    let shot: Shot
    @State private var preview: UIImage?
    @State private var isLoading = true

    // The shape has to be right from the start, since the popup keeps its first size.
    private var shape: CGSize {
        if let width = shot.width, let height = shot.height, width > 0, height > 0 {
            return CGSize(width: width, height: height)
        }
        return model.cachedThumbnail(shot)?.size ?? CGSize(width: 4, height: 3)
    }

    var body: some View {
        let scale = min(360 / shape.width, 480 / shape.height)
        Color(.secondarySystemBackground)
            .frame(width: shape.width * scale, height: shape.height * scale)
            .overlay {
                if let image = preview ?? model.cachedThumbnail(shot) {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .overlay { if isLoading { PhotoLoader() } }
            .accessibilityLabel(shot.name)
            .task {
                preview = await model.preview(shot)
                isLoading = false
            }
    }
}

extension CameraFile.Kind {
    var title: String {
        switch self {
        case .jpeg: "JPEG"
        case .raw: "RAW"
        case .video: "Video".translated
        }
    }
}

/// The bottom bar: what will be downloaded, how it's going, or how it went.
struct DownloadBar: View {
    @Bindable var model: GalleryModel
    let shots: [Shot]
    var offersNew = false
    @AppStorage("format") private var format = DownloadFormat.jpeg
    @Environment(LibraryModel.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var bounces = false

    private enum Stage { case none, downloading, looking, message, ready, offer }

    private var stage: Stage {
        if model.transfer != nil { return .downloading }
        if model.listed != nil { return .looking }
        if model.notice != nil { return .message }
        if !shots.isEmpty { return .ready }
        return hasOffer ? .offer : .none
    }

    var body: some View {
        ZStack {
            if !isEmpty {
                bar
                    .padding(.leading, 20)
                    .padding(.trailing, 8)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .glassEffect(.regular, in: .rect(cornerRadius: 30))
                    .padding(.horizontal)
                    .padding(.bottom, 4)
                    // Work that is going on has a button to stop it instead.
                    .modifier(SwipeAway(isOn: stage == .message) { model.notice = nil })
                    // Slides in and out like a notification.
                    .transition(reducesMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.spring(duration: 0.45, bounce: 0.25), value: stage)
        .task(id: shots.map(\.id)) { await model.loadSizes(of: shots) }
        // A message about the last download would hide the button for other photos. A download itself only takes photos out of the selection.
        .onChange(of: shots.map(\.id)) { old, new in
            if !Set(new).isSubset(of: old) { model.notice = nil }
        }
        .confirmationDialog("Which photos do you want?", isPresented: $model.asksStart, titleVisibility: .visible) {
            // The GX8 doesn't say when its photos were taken.
            if model.shots.first?.date == nil {
                Button("The newest 20") { model.downloadNew(from: .newest, as: format) }
            } else {
                Button("The latest day") { model.downloadNew(from: .latestDay, as: format) }
            }
            Button("Everything on the card") { model.downloadNew(from: .everything, as: format) }
        } message: {
            Text("From then on, you get what you took since the last time.")
        }
        .sensoryFeedback(trigger: model.notice) { _, new in
            new.map { $0.isError ? .error : .success }
        }
    }

    private var isEmpty: Bool { stage == .none }

    @ViewBuilder private var bar: some View {
        if let transfer = model.transfer {
            progress(transfer).transition(.blurReplace)
        } else if let listed = model.listed {
            looking(listed).transition(.blurReplace)
        } else if let notice = model.notice {
            message(notice).transition(.blurReplace)
        } else if !shots.isEmpty {
            ready.transition(.blurReplace)
        } else {
            offer.transition(.blurReplace)
        }
    }

    private var hasOffer: Bool {
        let new = model.new
        return offersNew && !(new.shots.isEmpty && new.isComplete)
    }
    private var files: [CameraFile] { shots.flatMap { $0.files(for: format) } }

    private func canChoose(_ shots: [Shot]) -> Bool { shots.contains { $0.raw != nil } }

    private var title: String {
        guard shots.count == 1 else { return countText(shots.count, videos: shots.count { $0.video != nil }) }
        return files.first?.kind.title ?? "JPEG"
    }

    private func estimateText(_ listed: [CameraFile]) -> String {
        let files = model.sized(listed)
        let estimate = model.brand.estimate(files)
        let exact = files.allSatisfy { $0.size != nil }
        let size = Int64(estimate.bytes).formatted(.byteCount(style: .file))
        let time = Duration.seconds(max(1, estimate.seconds.rounded()))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
        // The time wouldn't fit after this.
        if files.contains(where: \.isFromRAW) { return exact ? String(localized: "From RAW, \(size)") : String(localized: "From RAW, about \(size)") }
        return exact ? "\(size), \(time)" : String(localized: "About \(size), \(time)")
    }

    private var formatMenu: some View {
        Menu {
            Picker("Format", selection: $format) {
                ForEach(DownloadFormat.allCases, id: \.self) { Text($0.rawValue) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(format.rawValue)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
        }
        .accessibilityLabel("Format, \(format.rawValue)")
    }

    private var offer: some View {
        let new = model.new
        let isKnown = !model.seen.isEmpty && new.isComplete
        return HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(isKnown ? "\(new.shots.count) new" : "New photos").font(.headline)
                HStack(spacing: 8) {
                    if canChoose(new.shots) { formatMenu.font(.footnote.weight(.semibold)) }
                    if isKnown {
                        Text(estimateText(new.shots.flatMap { $0.files(for: format) }))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer()
            Button { model.downloadNew(as: format) } label: {
                Label("Get all new", systemImage: "arrow.down").font(.headline)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
    }

    private func looking(_ count: Int) -> some View {
        HStack(spacing: 14) {
            ProgressView()
            Text("Looking for new photos, \(count) so far").font(.subheadline).monospacedDigit()
            Spacer()
            stopButton
        }
    }

    private var stopButton: some View {
        Button("Stop downloading", systemImage: "xmark") { model.cancelDownload() }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .controlSize(.large)
    }

    private var ready: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                if canChoose(shots) {
                    formatMenu.font(.headline)
                } else {
                    Text(title)
                        .font(.headline)
                }
                Text(estimateText(files)).font(.footnote).foregroundStyle(.secondary)
            }
            .contentTransition(.numericText())
            .animation(.snappy, value: shots.count)
            .lineLimit(1)
            Spacer()
            Button { model.download(shots, as: format) } label: {
                Label("Download", systemImage: "arrow.down").font(.headline)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
    }

    private func progress(_ transfer: GalleryModel.Transfer) -> some View {
        let amounts = [transfer.done, transfer.total].map { Int64($0).formatted(.byteCount(style: .file)) }
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(transfer.isReconnecting ? "Reconnecting" : transfer.count == 1 ? "Downloading" : "Downloading \(transfer.number) of \(transfer.count)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: transfer.number)
                    Spacer()
                    if let speed = transfer.speed { Text("\(Int64(speed).formatted(.byteCount(style: .file)))/s") }
                }
                ProgressView(value: transfer.fraction)
                Text(transfer.total == 0 ? "Getting ready" : transfer.isExact ? "\(amounts[0]) of \(amounts[1])" : "\(amounts[0]) of about \(amounts[1])")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .lineLimit(1)
            stopButton
        }
    }

    private func message(_ notice: GalleryModel.Notice) -> some View {
        HStack {
            Label {
                Text(notice.text).font(.subheadline)
            } icon: {
                Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(notice.isError ? .yellow : .green)
                    .symbolEffect(.bounce, value: bounces)
                    .onAppear { bounces.toggle() }
            }
            Spacer()
            if !notice.photos.isEmpty {
                Button("Show") { show(notice.photos) }.font(.subheadline.weight(.semibold)).buttonStyle(.glass)
            }
            Button("Close", systemImage: "xmark") { model.notice = nil }
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
        }
        .task(id: notice) {
            guard !notice.isError else { return }
            // A message with a button needs time to reach it.
            try? await Task.sleep(for: .seconds(notice.photos.isEmpty ? 4 : 8))
            if !Task.isCancelled { model.notice = nil }
        }
    }

    /// One photo opens by itself, several open the Library. The camera stays connected.
    private func show(_ photos: [String]) {
        model.notice = nil
        if photos.count == 1 {
            library.show(photos, closesPhoto: true)
        } else {
            library.tab = .library
            library.restart()
        }
    }
}
