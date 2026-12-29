import CameraKit
import SwiftUI

/// How many photos are next to each other, in the Library and in a camera's gallery.
enum PhotosPerRow {
    static let key = "photosPerRow"
    static let usual = 3
    static let choices = 2...5

    static func columns(_ count: Int) -> [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 2), count: count) }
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

extension View {
    /// A chosen photo looks as in Apple's photo picker, which adds photos from the iPhone.
    func ticked(_ isSelected: Bool) -> some View {
        overlay { if isSelected { Color.white.opacity(0.2) } }
            .overlay(alignment: .bottomTrailing) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        // Not the accent color, which follows whatever the photo is in.
                        .background(.orange, in: .circle)
                        .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
                        .padding(6)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.2), value: isSelected)
    }

    /// Tells the grid where this photo is.
    func placed(_ id: String, in touch: GridTouch) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named("grid")) } action: { touch.place(id, at: $0) }
    }

    /// Pinching changes the size of the photos.
    func pinchesPhotos(_ touch: GridTouch) -> some View { modifier(PinchToResize(touch: touch)) }

    /// While selecting, dragging to the side and on chooses all on the way.
    func gridTouches(_ touch: GridTouch, isSelecting: Bool, selection: Binding<Set<String>>, order: @escaping () -> [String]) -> some View {
        modifier(GridTouches(touch: touch, isSelecting: isSelecting, selection: selection, order: order))
    }
}

/// Where the photos of a grid are, and what the fingers do there. Views don't follow its changes.
@MainActor
final class GridTouch {
    private var places: [String: (frame: CGRect, number: Int)] = [:]
    private var placed = 0
    private var pinched = Date.distantPast
    private var drag: DragSelection?
    private var last: String?

    /// The fingers of a pinch can also count as a tap.
    var ignoresTaps: Bool { Date.now.timeIntervalSince(pinched) < 0.4 }

    fileprivate func pinch() { pinched = .now }

    fileprivate func place(_ id: String, at frame: CGRect) {
        placed += 1
        places[id] = (frame, placed)
    }

    /// Photos out of sight don't tell when they move, so the one that told last is the one there.
    private func photo(at point: CGPoint) -> String? {
        places.filter { $0.value.frame.contains(point) }.max { $0.value.number < $1.value.number }?.key
    }

    fileprivate func start(at point: CGPoint, selected: Set<String>) {
        drag = photo(at: point).map { DragSelection(from: $0, selected: selected) }
        last = nil
    }

    /// Nil when nothing changes.
    fileprivate func move(to point: CGPoint, in order: () -> [String]) -> Set<String>? {
        guard let drag, let photo = photo(at: point), photo != last else { return nil }
        last = photo
        return drag.selection(to: photo, in: order())
    }
}

private struct GridTouches: ViewModifier {
    let touch: GridTouch
    let isSelecting: Bool
    @Binding var selection: Set<String>
    let order: () -> [String]
    @AppStorage(PhotosPerRow.key) private var perRow = PhotosPerRow.usual

    func body(content: Content) -> some View {
        content
            .coordinateSpace(.named("grid"))
            .gesture(DragToSelect(isOn: isSelecting) { touch.start(at: $0, selected: selection) } moved: { point in
                if let new = touch.move(to: point, in: order) { selection = new }
            })
            .animation(.snappy, value: perRow)
            .sensoryFeedback(.selection, trigger: perRow)
    }
}

/// On the whole list, since fingers often start beside the photos.
private struct PinchToResize: ViewModifier {
    let touch: GridTouch
    @AppStorage(PhotosPerRow.key) private var perRow = PhotosPerRow.usual
    @State private var before = PhotosPerRow.usual

    func body(content: Content) -> some View {
        content.gesture(Pinch { before = perRow } changed: { scale in
            touch.pinch()
            let wanted = Int((Double(before) / max(0.1, scale)).rounded())
            let new = min(max(wanted, PhotosPerRow.choices.lowerBound), PhotosPerRow.choices.upperBound)
            if new != perRow { perRow = new }
        })
    }
}

private struct Pinch: UIGestureRecognizerRepresentable {
    let started: () -> Void
    let changed: (Double) -> Void

    init(started: @escaping () -> Void, changed: @escaping (Double) -> Void) { (self.started, self.changed) = (started, changed) }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let pinch = UIPinchGestureRecognizer()
        pinch.delegate = context.coordinator
        return pinch
    }

    func handleUIGestureRecognizerAction(_ pinch: UIPinchGestureRecognizer, context: Context) {
        switch pinch.state {
        case .began: started()
        case .changed: changed(pinch.scale)
        default: break
        }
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
