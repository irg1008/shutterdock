import CameraKit
import SwiftUI

/// How many photos are next to each other, in the Library and in a camera's gallery.
enum PhotosPerRow {
    static let key = "photosPerRow"
    static let usual = 3
    static let choices = 2...5
}

/// The same as a pinch, for those who can't or don't know.
struct PerRowPicker: View {
    @AppStorage(PhotosPerRow.key) private var perRow = PhotosPerRow.usual

    var body: some View {
        Picker("Photos per row", systemImage: "square.grid.3x3", selection: $perRow) {
            ForEach(PhotosPerRow.choices, id: \.self) { Text(verbatim: "\($0)") }
        }
        .pickerStyle(.menu)
    }
}

/// Marks what is chosen, the same everywhere.
struct Tick: View {
    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            // Not the accent color, which follows whatever the photo is in.
            .background(.orange, in: .circle)
            .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
    }
}

extension View {
    /// A chosen photo looks as in Apple's photo picker, which adds photos from the iPhone.
    func ticked(_ isSelected: Bool) -> some View {
        overlay { if isSelected { Color.white.opacity(0.2) } }
            .overlay(alignment: .bottomTrailing) {
                if isSelected {
                    Tick()
                        .padding(6)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.2), value: isSelected)
    }

    /// Pinching changes the size of the photos, and a long list gets a handle to drag.
    func pinchesPhotos(_ touch: GridTouch) -> some View {
        modifier(PinchToResize(touch: touch)).modifier(ScrollHandle(touch: touch))
    }
}

struct GridGroup<Item> {
    let id: String
    /// Nil without one above the photos.
    let title: String?
    let items: [Item]
}

/// The photos in rows, with the groups below each other. It knows the place of each one and only makes those near the screen,
/// so the list has its real length from the start and nothing moves while scrolling.
struct PhotoGrid<Item, Cell: View>: View {
    let groups: [GridGroup<Item>]
    let touch: GridTouch
    let name: @MainActor (Item) -> String
    /// Beside the scroll handle.
    let label: @MainActor (GridGroup<Item>, Item) -> String?
    /// Nil while not selecting.
    let selection: Binding<Set<String>>?
    /// The picture of a photo if it's at hand, and otherwise the one to get.
    let image: @MainActor (Item) -> UIImage?
    let load: @MainActor (Item) async -> UIImage?
    @ViewBuilder let cell: @MainActor (Item) -> Cell
    @AppStorage(PhotosPerRow.key) private var perRow = PhotosPerRow.usual
    @ScaledMetric(relativeTo: .headline) private var titleHeight = 44.0
    @State private var width = 0.0
    @State private var window = Window(top: 0, height: 900)

    /// The part on screen. It changes in steps, so that scrolling a little costs nothing.
    private struct Window: Equatable {
        let top: Double
        let height: Double

        init(top: Double, height: Double) {
            self.top = (top / 200).rounded(.down) * 200
            self.height = (height / 200).rounded(.up) * 200
        }
    }

    private struct Shown: Identifiable {
        let id: String
        let item: Item
        let frame: CGRect
    }

    var body: some View {
        let map = GridMap(counts: groups.map(\.items.count), columns: perRow, width: width, title: groups.contains { $0.title != nil } ? titleHeight : 0)
        let _ = tell(map)
        let (top, bottom) = (window.top - 400, window.top + window.height + 600)
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: max(1, map.height))
            .background(alignment: .topLeading) { ScrollFinder(touch: touch).frame(width: 1, height: 1) }
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(shown(in: map, from: top, to: bottom)) { shown in
                        cell(shown.item)
                            .frame(width: shown.frame.width, height: shown.frame.height)
                            .offset(x: shown.frame.minX, y: shown.frame.minY)
                    }
                    if map.title > 0, width > 0 {
                        ForEach(map.groups(from: top, to: bottom).map { (id: groups[$0].id, index: $0) }, id: \.id) { group in
                            header(groups[group.index])
                                .frame(width: width, height: map.title)
                                .offset(y: map.starts[group.index])
                        }
                    }
                }
            }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .onGeometryChange(for: Window.self) { grid in
                let part = grid.bounds(of: .scrollView(axis: .vertical))
                return Window(top: Double(part?.minY ?? 0), height: Double(part?.height ?? 900))
            } action: { window = $0 }
            .gesture(DragToSelect(isOn: selection != nil) { touch.start(at: $0, selected: selection?.wrappedValue ?? []) } moved: { point in
                let order = { groups.flatMap { $0.items.map(name) } }
                if let new = touch.move(to: point, in: order) { selection?.wrappedValue = new }
            })
    }

    private func shown(in map: GridMap, from top: Double, to bottom: Double) -> [Shown] {
        map.places(from: top, to: bottom).map { place in
            let item = groups[place.group].items[place.item]
            return Shown(id: name(item), item: item, frame: map.frame(of: place))
        }
    }

    @ViewBuilder private func header(_ group: GridGroup<Item>) -> some View {
        if let title = group.title {
            let ids = selection == nil ? [] : Set(group.items.map(name))
            GridHeader(title: title, isAllSelected: selection.map { ids.isSubset(of: $0.wrappedValue) }) {
                guard let selection else { return }
                if ids.isSubset(of: selection.wrappedValue) { selection.wrappedValue.subtract(ids) } else { selection.wrappedValue.formUnion(ids) }
            }
        }
    }

    private func tell(_ map: GridMap) {
        let groups = groups
        func item(_ place: GridMap.Place) -> Item? {
            groups.indices.contains(place.group) && groups[place.group].items.indices.contains(place.item) ? groups[place.group].items[place.item] : nil
        }
        touch.map = map
        touch.titles = groups.map(\.title)
        touch.name = { item($0).map(name) ?? "" }
        touch.label = { place in item(place).flatMap { label(groups[place.group], $0) } }
        touch.picture = { item($0).flatMap(image) }
        touch.fetch = { if let photo = item($0) { await load(photo) } else { nil } }
    }
}

struct GridSection: Equatable {
    let name: String
    /// Its own title is on screen.
    let showsTitle: Bool
}

/// Where the photos of a grid are, and what the fingers do there. Views don't follow its changes.
@MainActor
final class GridTouch {
    fileprivate(set) var map = GridMap(counts: [], columns: PhotosPerRow.usual, width: 0, title: 0)
    fileprivate(set) var titles: [String?] = []
    fileprivate(set) var name: @MainActor (GridMap.Place) -> String = { _ in "" }
    fileprivate(set) var picture: @MainActor (GridMap.Place) -> UIImage? = { _ in nil }
    fileprivate(set) var fetch: @MainActor (GridMap.Place) async -> UIImage? = { _ in nil }
    fileprivate var label: @MainActor (GridMap.Place) -> String? = { _ in nil }
    private(set) lazy var zoom = GridZoom(self)
    private(set) weak var scroll: UIScrollView?
    private weak var mark: UIView?
    private var pinched = Date.distantPast
    private var drag: DragSelection?
    private var last: String?

    /// The fingers of a pinch can also count as a tap.
    var ignoresTaps: Bool { Date.now.timeIntervalSince(pinched) < 0.4 }

    func found(_ scroll: UIScrollView?, by mark: UIView) { (self.scroll, self.mark) = (scroll, mark) }

    /// Where the grid starts in the list.
    var top: Double? { scroll.flatMap { scroll in mark.map { $0.convert(CGPoint.zero, to: scroll).y } } }

    /// What the photos at this height of the screen are part of, below the bar. Nil above the grid.
    func section(beside height: Double) -> GridSection? {
        guard let scroll, let top else { return nil }
        let seen = scroll.contentOffset.y + scroll.adjustedContentInset.top - top
        guard seen + height >= 0, let place = map.nearest(to: CGPoint(x: 0, y: seen + height)), let name = label(place) else { return nil }
        return GridSection(name: name, showsTitle: map.title > 0 && !map.hasTitle(of: place.group, above: seen))
    }

    fileprivate func pinch() { pinched = .now }

    fileprivate func start(at point: CGPoint, selected: Set<String>) {
        drag = map.photo(at: point).map { DragSelection(from: name($0), selected: selected) }
        last = nil
    }

    /// Nil when nothing changes.
    fileprivate func move(to point: CGPoint, in order: () -> [String]) -> Set<String>? {
        guard let drag, let photo = map.photo(at: point).map(name), photo != last else { return nil }
        last = photo
        return drag.selection(to: photo, in: order())
    }
}

/// On the whole list, since fingers often start beside the photos.
private struct PinchToResize: ViewModifier {
    let touch: GridTouch
    @AppStorage(PhotosPerRow.key) private var perRow = PhotosPerRow.usual

    func body(content: Content) -> some View {
        content.gesture(Pinch { pinch in
            touch.pinch()
            switch pinch.state {
            case .began: touch.zoom.begin(at: pinch.location(in: nil)) { perRow = $0 }
            case .changed: touch.zoom.change(pinch.scale)
            case .ended, .cancelled, .failed: touch.zoom.end(pinch.scale, speed: pinch.state == .ended ? pinch.velocity : 0)
            default: break
            }
        })
    }
}

private struct Pinch: UIGestureRecognizerRepresentable {
    let moved: (UIPinchGestureRecognizer) -> Void

    init(moved: @escaping (UIPinchGestureRecognizer) -> Void) { self.moved = moved }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let pinch = UIPinchGestureRecognizer()
        pinch.delegate = context.coordinator
        return pinch
    }

    func handleUIGestureRecognizerAction(_ pinch: UIPinchGestureRecognizer, context: Context) {
        moved(pinch)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

/// Starts to the side only, so that scrolling still works while selecting. From then on it goes anywhere.
private struct DragToSelect: UIGestureRecognizerRepresentable {
    let isOn: Bool
    let started: (CGPoint) -> Void
    let moved: (CGPoint) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        pan.isEnabled = isOn
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        if pan.isEnabled != isOn { pan.isEnabled = isOn }
        context.coordinator.moved = moved
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let point = context.converter.localLocation
        switch pan.state {
        case .began:
            // It only counts as a drag after some way, which can be on the next photo already.
            let way = pan.translation(in: pan.view)
            started(CGPoint(x: point.x - way.x, y: point.y - way.y))
            moved(point)
            context.coordinator.moved = moved
            context.coordinator.start(pan, at: point)
        case .changed: moved(point)
        default: context.coordinator.stop()
        }
    }

    /// Scrolls while the finger is near the top or the bottom.
    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var moved: (CGPoint) -> Void = { _ in }
        private weak var pan: UIPanGestureRecognizer?
        private weak var scroll: UIScrollView?
        private var link: CADisplayLink?
        /// From a place in the scroll view to the same one in the grid.
        private var way = CGSize.zero

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y)
        }

        /// Scrolling, and going back with a swipe, wait until this one is ruled out.
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }

        func start(_ pan: UIPanGestureRecognizer, at point: CGPoint) {
            stop()
            var view = pan.view?.window?.hitTest(pan.location(in: nil), with: nil)
            while let next = view, !(next is UIScrollView) { view = next.superview }
            guard let scroll = view as? UIScrollView else { return }
            let place = pan.location(in: scroll)
            (self.pan, self.scroll) = (pan, scroll)
            way = CGSize(width: point.x - place.x, height: point.y - place.y)
            link = CADisplayLink(target: self, selector: #selector(tick))
            link?.add(to: .main, forMode: .common)
        }

        func stop() {
            link?.invalidate()
            link = nil
        }

        @objc private func tick(_ link: CADisplayLink) {
            guard let pan, let scroll else { return stop() }
            let inset = scroll.adjustedContentInset
            let y = pan.location(in: scroll).y - scroll.contentOffset.y
            let (top, bottom) = (inset.top + 60, scroll.bounds.height - inset.bottom - 60)
            let past = y < top ? y - top : y > bottom ? y - bottom : 0
            guard past != 0 else { return }
            let step = min(max(past, -80), 80) * 12 * (link.targetTimestamp - link.timestamp)
            let end = max(-inset.top, scroll.contentSize.height + inset.bottom - scroll.bounds.height)
            let next = min(max(scroll.contentOffset.y + step, -inset.top), end)
            guard next != scroll.contentOffset.y else { return }
            scroll.contentOffset.y = next
            let place = pan.location(in: scroll)
            moved(CGPoint(x: place.x + way.width, y: place.y + way.height))
        }
    }
}
