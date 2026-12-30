import EditKit
import SwiftUI

/// The finished photo. It rests in the free part of the screen, and fills all of it when zoomed, behind the buttons.
/// Holding it shows the original.
struct ZoomStage: UIViewRepresentable {
    let picture: CGImage
    let original: CGImage?
    /// What the buttons and tools cover.
    let covered: EdgeInsets
    /// Room beside the photo, for a light outside of it.
    let margin: Double
    /// Where the light of an effect is, from 0 to 1 across the photo and down, or outside of that. Nil without one.
    let light: CGPoint?
    /// What fingers do to an effect. Nil without one, and then they move and zoom the photo.
    let handled: ((Handling) -> Void)?
    /// The photos to swipe to. Nil for a single photo.
    var browsing: Browsing?
    @Binding var showsOriginal: Bool

    struct Browsing {
        /// How the photo before and the one after look.
        let before: CGImage?
        let after: CGImage?
        let canGoBack: Bool
        let canGoOn: Bool
        /// Leads to the photo before, -1, or after, 1.
        let go: (Int) -> Void
    }

    enum Handling {
        case startsTurning, startsScaling
        /// In degrees, to the left.
        case turned(Double)
        case scaled(Double)
        /// By shares of the photo, to the right and up.
        case moved(Double, Double)
    }

    func makeUIView(context: Context) -> StageView { StageView() }

    func updateUIView(_ view: StageView, context: Context) {
        view.covered = UIEdgeInsets(top: covered.top, left: covered.leading, bottom: covered.bottom, right: covered.trailing)
        view.margin = margin
        view.held = { showsOriginal = $0 }
        view.show(picture)
        view.handled = handled
        view.browsing = handled == nil ? browsing : nil
        view.light = showsOriginal ? nil : light
        view.showOriginal(showsOriginal ? original : nil)
    }

    final class StageView: UIScrollView, UIScrollViewDelegate {
        var held: (Bool) -> Void = { _ in }
        var covered = UIEdgeInsets.zero {
            didSet { if covered != oldValue { setNeedsLayout() } }
        }
        var margin = 0.0 {
            didSet {
                guard margin != oldValue else { return }
                setNeedsLayout()
                if window != nil { UIView.animate(withDuration: 0.25) { self.layoutIfNeeded() } }
            }
        }
        var light: CGPoint? {
            didSet { if light != oldValue { placeLight() } }
        }
        var handled: ((Handling) -> Void)? {
            didSet { if (handled == nil) != (oldValue == nil) { shareFingers() } }
        }
        var browsing: Browsing? {
            didSet { browser.isEnabled = browsing != nil }
        }
        private let browser = UIPanGestureRecognizer()
        /// The photos beside this one, only while a finger moves them.
        private let neighbors = [-1: UIImageView(), 1: UIImageView()]
        private static let gap = 24.0
        private var isSettling = false
        private let mover = UIPanGestureRecognizer()
        private lazy var hands: [UIGestureRecognizer] = [UIRotationGestureRecognizer(), UIPinchGestureRecognizer(), mover]
        private let alongside = Alongside()
        private let handle = LightHandle()
        private let photo = UIImageView()
        private let original = UIImageView()
        private var picture: CGImage?
        /// The photo's size and the free part it was last fitted into.
        private var fitted: (size: CGSize, free: CGRect)?

        init() {
            super.init(frame: .zero)
            delegate = self
            maximumZoomScale = 8
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            backgroundColor = .clear
            photo.isAccessibilityElement = true
            photo.accessibilityLabel = String(localized: "Edited photo")
            photo.accessibilityTraits = .image
            original.isHidden = true
            addSubview(photo)
            addSubview(original)
            addSubview(handle)
            let tap = UITapGestureRecognizer(target: self, action: #selector(doubleTap))
            tap.numberOfTapsRequired = 2
            addGestureRecognizer(tap)
            // Only after a moment, so that zooming doesn't flash the original.
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(hold))
            hold.minimumPressDuration = 0.25
            addGestureRecognizer(hold)
            for (hand, action) in zip(hands, [#selector(turnEffect), #selector(scaleEffect), #selector(moveEffect)]) {
                hand.addTarget(self, action: action)
                hand.delegate = alongside
                hand.isEnabled = false
                addGestureRecognizer(hand)
            }
            for neighbor in neighbors.values {
                neighbor.isHidden = true
                addSubview(neighbor)
            }
            browser.isEnabled = false
            browser.maximumNumberOfTouches = 1
            browser.addTarget(self, action: #selector(browse))
            addGestureRecognizer(browser)
            panGestureRecognizer.require(toFail: browser)
            alongside.starts = { [unowned self] in $0 !== mover || movesEffect(mover) }
            panGestureRecognizer.require(toFail: mover)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

        func show(_ next: CGImage) {
            guard picture !== next else { return }
            picture = next
            photo.image = UIImage(cgImage: next)
            setNeedsLayout()
        }

        func showOriginal(_ image: CGImage?) {
            photo.accessibilityLabel = image == nil ? String(localized: "Edited photo") : String(localized: "Original photo")
            photo.alpha = image == nil ? 1 : 0
            original.isHidden = image == nil
            guard let image else { return }
            original.image = UIImage(cgImage: image)
            let size = CGSize(width: image.width, height: image.height)
            if let fitted, same(size, fitted.size) {
                original.frame = photo.frame
            } else {
                // Cropped, so it has another shape, and is shown whole.
                original.frame = fit(size, in: free.offsetBy(dx: contentOffset.x, dy: contentOffset.y))
            }
        }

        private var free: CGRect { CGRect(origin: .zero, size: bounds.size).inset(by: covered).insetBy(dx: margin, dy: 0) }

        private func same(_ one: CGSize, _ other: CGSize) -> Bool {
            abs(one.width * other.height - other.width * one.height) < 0.01 * one.width * other.height
        }

        private func fit(_ size: CGSize, in frame: CGRect) -> CGRect {
            let scale = min(frame.width / size.width, frame.height / size.height)
            let fitted = CGSize(width: size.width * scale, height: size.height * scale)
            return CGRect(x: frame.midX - fitted.width / 2, y: frame.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            defer { placeLight() }
            guard let picture, free.width > 0, free.height > 0 else { return }
            let size = CGSize(width: picture.width, height: picture.height)
            // A new color keeps the zoom, and a new shape starts over.
            if let fitted, fitted.free == free, same(size, fitted.size) { return }
            fitted = (size, free)
            zoomScale = 1
            let place = fit(size, in: free).size
            photo.frame = CGRect(origin: .zero, size: place)
            contentSize = place
            center()
            contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
        }

        /// Lets every edge of the photo reach the free part, and keeps a small photo in its middle.
        private func center() {
            let across = max(0, (free.width - contentSize.width) / 2)
            let along = max(0, (free.height - contentSize.height) / 2)
            contentInset = UIEdgeInsets(
                top: free.minY + along, left: free.minX + across,
                bottom: bounds.height - free.maxY + along, right: bounds.width - free.maxX + across
            )
        }

        /// Fingers belong to the chosen effect, or else to the photo. A double tap still zooms.
        private func shareFingers() {
            hands.forEach { $0.isEnabled = handled != nil }
            alongside.hands = hands
            pinchGestureRecognizer?.isEnabled = handled == nil
            panGestureRecognizer.maximumNumberOfTouches = handled == nil ? .max : 1
        }

        /// On a zoomed photo, a swipe only moves it.
        override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard gesture === browser else { return super.gestureRecognizerShouldBegin(gesture) }
            let way = browser.velocity(in: self)
            return zoomScale <= 1 && !isSettling && abs(way.x) > abs(way.y)
        }

        /// Where the content rests when the photo isn't zoomed.
        private var rest: CGPoint { CGPoint(x: -contentInset.left, y: -contentInset.top) }

        /// The photo follows the finger, with the next one beside it.
        @objc private func browse(_ hand: UIPanGestureRecognizer) {
            guard let browsing else { return leaveNeighbors() }
            let page = bounds.width + Self.gap
            let way = hand.translation(in: self).x
            let step = way < 0 ? 1 : -1
            let canGo = step == 1 ? browsing.canGoOn : browsing.canGoBack
            let next = step == 1 ? browsing.after : browsing.before
            switch hand.state {
            case .began, .changed:
                if hand.state == .began { place([-1: browsing.before, 1: browsing.after], page) }
                // Nothing to go to, so it only gives way a little.
                contentOffset.x = rest.x - (canGo ? way : way * 0.3)
            case .ended:
                let speed = hand.velocity(in: self).x
                let isFar = abs(way) > bounds.width * 0.3 || speed * way > 0 && abs(speed) > 300
                guard canGo, isFar else { return settle(at: rest.x) {} }
                guard let next else { return settle(at: rest.x) { browsing.go(step) } }
                settle(at: rest.x + page * Double(step)) { [self] in
                    show(next)
                    layoutIfNeeded()
                    contentOffset = rest
                    browsing.go(step)
                }
            default: settle(at: rest.x) {}
            }
        }

        private func place(_ pictures: [Int: CGImage?], _ page: Double) {
            for (step, view) in neighbors {
                guard let picture = pictures[step] ?? nil else {
                    view.isHidden = true
                    continue
                }
                view.image = UIImage(cgImage: picture)
                let size = CGSize(width: picture.width, height: picture.height)
                view.frame = fit(size, in: free.offsetBy(dx: rest.x + page * Double(step), dy: rest.y))
                view.isHidden = false
            }
        }

        private func leaveNeighbors() {
            neighbors.values.forEach { $0.isHidden = true }
            isSettling = false
        }

        private func settle(at x: Double, then done: @escaping () -> Void) {
            isSettling = true
            UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseOut) {
                self.contentOffset.x = x
            } completion: { _ in
                done()
                self.leaveNeighbors()
            }
        }

        @objc private func turnEffect(_ hand: UIRotationGestureRecognizer) {
            if hand.state == .began { handled?(.startsTurning) }
            handled?(.turned(-hand.rotation * 180 / .pi))
            hand.rotation = 0
        }

        @objc private func scaleEffect(_ hand: UIPinchGestureRecognizer) {
            if hand.state == .began { handled?(.startsScaling) }
            handled?(.scaled(hand.scale))
            hand.scale = 1
        }

        @objc private func moveEffect(_ hand: UIPanGestureRecognizer) {
            let step = hand.translation(in: self)
            hand.setTranslation(.zero, in: self)
            guard photo.frame.width > 0, photo.frame.height > 0 else { return }
            handled?(.moved(step.x / photo.frame.width, -step.y / photo.frame.height))
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }
        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            center()
            placeLight()
        }

        /// Stays on screen, even when the light is further away.
        private func placeLight() {
            handle.isHidden = light == nil
            guard let light else { return }
            let visible = CGRect(origin: contentOffset, size: bounds.size).inset(by: covered).insetBy(dx: 14, dy: 14)
            handle.center = CGPoint(
                x: min(visible.maxX, max(visible.minX, photo.frame.minX + photo.frame.width * light.x)),
                y: min(visible.maxY, max(visible.minY, photo.frame.minY + photo.frame.height * light.y))
            )
        }

        /// One finger anywhere moves the effect. On a zoomed photo it moves the photo, unless it starts on the light.
        private func movesEffect(_ hand: UIPanGestureRecognizer) -> Bool {
            if hand.numberOfTouches > 1 || zoomScale <= 1 { return true }
            let (now, way) = (hand.location(in: handle), hand.translation(in: self))
            return !handle.isHidden && handle.bounds.contains(CGPoint(x: now.x - way.x, y: now.y - way.y))
        }

        @objc private func doubleTap(_ tap: UITapGestureRecognizer) {
            if zoomScale > 1 { return setZoomScale(1, animated: true) }
            let point = tap.location(in: photo)
            let size = CGSize(width: bounds.width / 3, height: bounds.height / 3)
            zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }

        @objc private func hold(_ press: UILongPressGestureRecognizer) {
            switch press.state {
            case .began: held(true)
            case .ended, .cancelled, .failed: held(false)
            default: break
            }
        }
    }
}

/// Lets two fingers turn, scale and move at the same time.
private final class Alongside: NSObject, UIGestureRecognizerDelegate {
    var hands: [UIGestureRecognizer] = []
    var starts: (UIGestureRecognizer) -> Bool = { _ in true }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { starts(gesture) }

    func gestureRecognizer(
        _ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { hands.contains(other) }
}

/// A ring where the light is, seen on dark and bright photos.
private final class LightHandle: UIView {
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        isHidden = true
        isAccessibilityElement = true
        accessibilityLabel = "Light".translated
        accessibilityHint = String(localized: "Drag to move where the light comes from")
        let ring = CAShapeLayer()
        ring.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 14, dy: 14)).cgPath
        ring.fillColor = UIColor.white.withAlphaComponent(0.15).cgColor
        ring.strokeColor = UIColor.white.cgColor
        ring.lineWidth = 2
        ring.shadowOpacity = 0.6
        ring.shadowRadius = 3
        ring.shadowOffset = .zero
        layer.addSublayer(ring)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }
}

/// The whole photo behind the part that is kept, with the rest blurred. The photo follows the fingers, and the frame stays.
struct CropStage: View {
    let whole: EditorModel.Whole
    @Binding var crop: Crop
    /// Whether the edges can be dragged.
    let isFree: Bool
    /// What the buttons and tools cover.
    let covered: EdgeInsets
    @State private var isMoving = false
    /// While an edge is dragged, the photo stays still and only the frame changes.
    @State private var resizing: Resizing?

    private struct Resizing {
        let start: Crop
        let sides: Crop.Sides
        let scale: Double
    }

    /// From the middle of the screen, so that the edges that aren't dragged stay in place.
    private func shift(of kept: Crop.Placement) -> CGSize {
        guard let resizing else { return .zero }
        let old = resizing.start.placement(in: whole.size).size
        return CGSize(
            width: resizing.sides.x * (kept.size.width - old.width) / 2 * resizing.scale,
            height: -resizing.sides.y * (kept.size.height - old.height) / 2 * resizing.scale
        )
    }

    var body: some View {
        GeometryReader { space in
            let free = CGRect(
                x: covered.leading + 18, y: covered.top + 18,
                width: max(1, space.size.width - covered.leading - covered.trailing - 36),
                height: max(1, space.size.height - covered.top - covered.bottom - 36)
            )
            let kept = crop.placement(in: whole.size)
            let scale = resizing?.scale ?? min(free.width / kept.size.width, free.height / kept.size.height)
            let moved = shift(of: kept)
            let frame = CGSize(width: kept.size.width * scale, height: kept.size.height * scale)
            ZStack {
                placed(whole.blurred, kept, scale, frame)
                // Sharper while it moves, to see what else could be kept.
                placed(whole.sharp, kept, scale, frame).opacity(isMoving ? 0.6 : 0)
                Color.black.opacity(isMoving ? 0.35 : 0.5)
                    .frame(width: space.size.width * 2, height: space.size.height * 2)
                placed(whole.sharp, kept, scale, frame)
                    .clipped()
                    .overlay { CropGuides(crop: crop) }
                    .accessibilityHidden(true)
                // On its own, since the part above counts as large as the whole photo.
                Color.clear
                    .frame(width: frame.width, height: frame.height)
                    .accessibilityElement()
                    .accessibilityLabel("Part to keep")
                    .accessibilityValue(Crop.ratio(of: kept.size))
                    .accessibilityAddTraits(.isImage)
                if isFree {
                    RatioLabel(ratio: Crop.ratio(of: kept.size), isResizing: resizing != nil)
                        .padding(.bottom, 14)
                        .frame(width: frame.width, height: frame.height, alignment: .bottom)
                }
            }
            .frame(width: frame.width, height: frame.height)
            .position(x: free.midX + moved.width, y: free.midY + moved.height)
            CropPad(
                middle: CGPoint(x: free.midX, y: free.midY),
                moving: { now in withAnimation(.easeOut(duration: 0.25)) { isMoving = now } },
                moved: { crop.move(by: $0, in: whole.size, shownWidth: frame.width) },
                thrown: { distance in
                    withAnimation(.smooth(duration: 0.5)) { crop.move(by: distance, in: whole.size, shownWidth: frame.width) }
                },
                zoomed: { crop.zoom(by: $0, at: $1, in: whole.size, shownWidth: frame.width) },
                frame: isFree ? CGRect(x: free.midX - frame.width / 2, y: free.midY - frame.height / 2, width: frame.width, height: frame.height) : nil,
                grabbed: { resizing = Resizing(start: crop, sides: $0, scale: scale) },
                dragged: { distance in
                    guard let resizing else { return }
                    let width = resizing.start.placement(in: whole.size).size.width * resizing.scale
                    crop = resizing.start.resized(resizing.sides, by: distance, in: whole.size, shownWidth: width)
                },
                released: { withAnimation(.smooth(duration: 0.35)) { resizing = nil } }
            )
            .accessibilityHidden(true)
        }
    }

    private func placed(_ image: CGImage, _ kept: Crop.Placement, _ scale: Double, _ frame: CGSize) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .frame(width: whole.size.width * scale, height: whole.size.height * scale)
            .offset(x: -kept.center.x * scale, y: kept.center.y * scale)
            .rotationEffect(.degrees(crop.angle))
            .frame(width: frame.width, height: frame.height)
    }
}

/// The shape of a free crop, shown when it's chosen and while it changes.
private struct RatioLabel: View {
    let ratio: String
    let isResizing: Bool
    @State private var isShown = true

    var body: some View {
        Text(ratio)
            // Grabbing an edge, and passing a known shape such as 3:2.
            .sensoryFeedback(.impact(weight: .light), trigger: isResizing) { _, new in new }
            .sensoryFeedback(.selection, trigger: ratio) { _, new in isResizing && new.allSatisfy { $0.isNumber || $0 == ":" } }
            .font(.subheadline.weight(.semibold)).monospacedDigit()
            .fixedSize()
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.black.opacity(0.6), in: .capsule)
            .opacity(isShown || isResizing ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: ratio) {
                isShown = true
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.3)) { isShown = false } }
            }
    }
}

/// Drags and pinches at the same time, which SwiftUI's own gestures can't do smoothly.
private struct CropPad: UIViewRepresentable {
    let middle: CGPoint
    let moving: (Bool) -> Void
    let moved: (CGSize) -> Void
    let thrown: (CGSize) -> Void
    /// How much closer, and where the fingers are, from the middle of the frame.
    let zoomed: (Double, CGSize) -> Void
    /// Where the edges to drag are. Nil when the shape is fixed.
    let frame: CGRect?
    let grabbed: (Crop.Sides) -> Void
    /// The whole way since the edge was grabbed.
    let dragged: (CGSize) -> Void
    let released: () -> Void

    /// The edges near a finger. They are easier to hit from outside than their thin line.
    func sides(at point: CGPoint) -> Crop.Sides? {
        guard let frame, frame.insetBy(dx: -30, dy: -30).contains(point) else { return nil }
        // Leaves room to move the photo inside of a small frame.
        let (across, along) = (min(30, frame.width / 4), min(30, frame.height / 4))
        let x: Double = point.x < frame.minX + across ? -1 : point.x > frame.maxX - across ? 1 : 0
        let y: Double = point.y < frame.minY + along ? 1 : point.y > frame.maxY - along ? -1 : 0
        return x == 0 && y == 0 ? nil : Crop.Sides(x: x, y: y)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan))
        pan.maximumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch))
        for gesture in [pan, pinch] {
            gesture.delegate = context.coordinator
            view.addGestureRecognizer(gesture)
        }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.pad = self }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var pad: CropPad
        private var active = 0 {
            didSet { if (active > 0) != (oldValue > 0) { pad.moving(active > 0) } }
        }

        /// Where the first finger came down. A drag only counts after a short way, which can be off the edge already.
        private var touch = CGPoint.zero
        private var isResizing = false

        init(_ pad: CropPad) { self.pad = pad }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if gesture is UIPanGestureRecognizer, gesture.numberOfTouches == 0 { self.touch = touch.location(in: gesture.view) }
            return true
        }

        private func resize(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .changed:
                let way = gesture.translation(in: gesture.view)
                pad.dragged(CGSize(width: way.x, height: way.y))
            case .ended, .cancelled, .failed:
                isResizing = false
                active = max(0, active - 1)
                pad.released()
            default: break
            }
        }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            if gesture.state == .began, gesture.numberOfTouches == 1, let sides = pad.sides(at: touch) {
                isResizing = true
                active += 1
                pad.grabbed(sides)
                return
            }
            if isResizing { return resize(gesture) }
            switch gesture.state {
            case .began: active += 1
            case .changed:
                let step = gesture.translation(in: gesture.view)
                gesture.setTranslation(.zero, in: gesture.view)
                pad.moved(CGSize(width: step.x, height: step.y))
            case .ended:
                let speed = gesture.velocity(in: gesture.view)
                pad.thrown(CGSize(width: speed.x * 0.12, height: speed.y * 0.12))
                active -= 1
            case .cancelled, .failed: active = max(0, active - 1)
            default: break
            }
        }

        @objc func pinch(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .began: active += 1
            case .changed:
                guard !isResizing else { return gesture.scale = 1 }
                let place = gesture.location(in: gesture.view)
                pad.zoomed(gesture.scale, CGSize(width: place.x - pad.middle.x, height: place.y - pad.middle.y))
                gesture.scale = 1
            case .ended, .cancelled, .failed: active = max(0, active - 1)
            default: break
            }
        }

        func gestureRecognizer(
            _ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { other.view === gesture.view }
    }
}
