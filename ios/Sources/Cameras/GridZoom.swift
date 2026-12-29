import CameraKit
import SwiftUI

/// Resizes the photos of a grid while two fingers pinch. It draws on a layer of its own above the grid, which itself only
/// changes once, behind that layer, when the fingers are done.
@MainActor
final class GridZoom: NSObject {
    private struct Sheet {
        let view: UIView
        /// Around the pinched photo.
        let photos: CALayer
        /// Aren't scaled. The height is the one from the middle of the pinched photo.
        let titles: [(label: UILabel, y: Double)]
    }

    private enum Phase { case resting, pinching, settling, leaving }

    private unowned let touch: GridTouch
    private var phase = Phase.resting
    private var pinch: GridPinch?
    private var start = 3.0
    /// How many would fit now, with fractions.
    private var fitting = 3.0
    private var sheets: [Int: Sheet] = [:]
    private let cover = UIView()
    private let clip = UIView()
    private var following: NSKeyValueObservation?
    private var loading: [GridMap.Place: [CALayer]] = [:]
    private var loader: Task<Void, Never>?
    private var link: CADisplayLink?
    private var settling = (from: 3.0, to: 3, since: 0.0)
    private var show: (Int) -> Void = { _ in }
    private let haptics = UISelectionFeedbackGenerator()

    init(_ touch: GridTouch) {
        self.touch = touch
        super.init()
        cover.isUserInteractionEnabled = false
        cover.isAccessibilityElement = false
        cover.accessibilityElementsHidden = true
        clip.clipsToBounds = true
        cover.addSubview(clip)
    }

    /// The finger is in the window.
    func begin(at finger: CGPoint, show: @escaping (Int) -> Void) {
        guard phase == .resting, let scroll = touch.scroll, let top = touch.top else { return }
        let map = touch.map
        let point = scroll.convert(finger, from: nil)
        guard let place = map.nearest(to: CGPoint(x: point.x, y: point.y - top)) else { return }
        let inset = scroll.adjustedContentInset
        // Otherwise the same two fingers also scroll.
        scroll.panGestureRecognizer.isEnabled = false
        phase = .pinching
        self.show = show
        pinch = GridPinch(map, at: place, on: GridPinch.Screen(
            offset: scroll.contentOffset.y, height: scroll.bounds.height, top: inset.top, bottom: inset.bottom,
            gridTop: top, rest: max(0, scroll.contentSize.height - top - map.height)
        ), choices: PhotosPerRow.choices)
        (start, fitting) = (Double(map.columns), Double(map.columns))
        haptics.prepare()

        scroll.addSubview(cover)
        pin(to: scroll)
        // Stays in place, also when the list gets shorter behind it.
        following = scroll.observe(\.contentOffset) { [weak self] scroll, _ in
            MainActor.assumeIsolated { self?.pin(to: scroll) }
        }
        draw()
        cover.alpha = 0
        UIView.animate(withDuration: 0.1) { self.cover.alpha = 1 }
    }

    /// The scale of the fingers since the pinch began.
    func change(_ scale: Double) {
        guard phase == .pinching, let pinch else { return }
        move(to: pinch.fitting(start / max(0.1, scale)))
    }

    /// The speed is how much the scale changes in a second.
    func end(_ scale: Double, speed: Double) {
        guard phase == .pinching, let pinch else { return }
        phase = .settling
        // A quick pinch goes on a little.
        let wanted = pinch.fitting(start / max(0.1, scale + speed * 0.1))
        let target = min(max(Int(wanted.rounded()), PhotosPerRow.choices.lowerBound), PhotosPerRow.choices.upperBound)
        settling = (fitting, target, CACurrentMediaTime())
        link = CADisplayLink(target: self, selector: #selector(settle))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func settle() {
        let part = min(1, (CACurrentMediaTime() - settling.since) / 0.32)
        let eased = 1 - pow(1 - part, 3)
        move(to: settling.from + (Double(settling.to) - settling.from) * eased)
        guard part == 1 else { return }
        link?.invalidate()
        link = nil
        phase = .leaving
        Task { await finish() }
    }

    /// The grid takes the new size and place behind the layer, which then fades.
    private func finish() async {
        if let pinch, let scroll = touch.scroll, let map = pinch.maps[settling.to], let stop = pinch.stops[settling.to] {
            if map.columns != touch.map.columns {
                let rest = scroll.contentSize.height - touch.map.height
                show(map.columns)
                for _ in 0..<20 {
                    try? await Task.sleep(for: .milliseconds(16))
                    if touch.map.columns == map.columns, abs(scroll.contentSize.height - rest - map.height) < 2 { break }
                }
                scroll.contentOffset.y = stop.offset
                // The photos there come in with the next frames.
                try? await Task.sleep(for: .milliseconds(70))
            }
            scroll.panGestureRecognizer.isEnabled = true
        }
        UIView.animate(withDuration: 0.15, delay: 0, options: .allowUserInteraction) { self.cover.alpha = 0 } completion: { _ in
            MainActor.assumeIsolated { self.clear() }
        }
    }

    private func clear() {
        following = nil
        loader?.cancel()
        loader = nil
        loading = [:]
        cover.removeFromSuperview()
        sheets.values.forEach { $0.view.removeFromSuperview() }
        sheets = [:]
        pinch = nil
        phase = .resting
    }

    /// Covers what is on screen of the grid, and nothing above it.
    private func pin(to scroll: UIScrollView) {
        let size = scroll.bounds.size
        let above = min(size.height, max(0, (touch.top ?? 0) - scroll.contentOffset.y))
        cover.frame = CGRect(x: 0, y: scroll.contentOffset.y, width: size.width, height: size.height)
        clip.frame = CGRect(x: 0, y: above, width: size.width, height: size.height - above)
        clip.bounds = CGRect(x: 0, y: above, width: size.width, height: size.height - above)
    }

    private func move(to next: Double) {
        if Int(next.rounded()) != Int(fitting.rounded()) {
            haptics.selectionChanged()
            haptics.prepare()
        }
        fitting = next
        draw()
    }

    private func draw() {
        guard let pinch else { return }
        let (first, second, covered) = pinch.grids(at: fitting)
        let center = pinch.center(at: fitting)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for columns in [first, second].compactMap({ $0 }) where sheets[columns] == nil { sheets[columns] = sheet(columns, pinch) }
        for (columns, sheet) in sheets {
            sheet.view.isHidden = columns != first && columns != second
            guard !sheet.view.isHidden else { continue }
            sheet.view.alpha = columns == first ? 1 : covered
            let scale = pinch.scale(of: columns, at: fitting)
            sheet.photos.position = center
            sheet.photos.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
            for title in sheet.titles { title.label.center.y = center.y + title.y * scale }
        }
        CATransaction.commit()
        load()
    }

    private func sheet(_ columns: Int, _ pinch: GridPinch) -> Sheet {
        let size = cover.bounds.size
        let view = UIView(frame: CGRect(origin: .zero, size: size))
        view.backgroundColor = .systemBackground
        let photos = CALayer()
        photos.bounds = .zero
        view.layer.addSublayer(photos)
        var titles: [(UILabel, Double)] = []
        if let map = pinch.maps[columns] {
            let middle = map.frame(of: pinch.place)
            // As far as it gets when it's the smallest.
            let near = [columns - 1, columns, columns + 1].compactMap { pinch.stops[$0]?.center.y }
            let least = min(1, pinch.scale(of: columns, at: min(Double(columns + 1), Double(pinch.choices.upperBound) + 0.4)))
            let top = middle.midY - (near.max() ?? 0) / least
            let bottom = middle.midY + (size.height - (near.min() ?? 0)) / least
            for group in map.groups(from: top, to: bottom) {
                for row in map.rows(of: group, from: top, to: bottom) {
                    // Rows go on to the sides, with the photos before and after.
                    for column in -columns..<columns * 2 {
                        let item = row * columns + column
                        guard item >= 0, item < map.counts[group] else { continue }
                        let layer = CALayer()
                        layer.frame = map.frame(group: group, row: row, column: column).offsetBy(dx: -middle.midX, dy: -middle.midY)
                        layer.backgroundColor = UIColor.secondarySystemBackground.resolvedColor(with: cover.traitCollection).cgColor
                        layer.contentsGravity = .resizeAspectFill
                        layer.masksToBounds = true
                        let photo = GridMap.Place(group: group, item: item)
                        if let image = touch.picture(photo) { layer.contents = image.upright } else { loading[photo, default: []].append(layer) }
                        photos.addSublayer(layer)
                    }
                }
                guard map.title > 0, let text = touch.titles[group] else { continue }
                let label = UILabel()
                label.text = text
                label.font = .preferredFont(forTextStyle: .headline)
                label.frame = CGRect(x: 16, y: 0, width: size.width - 32, height: map.title)
                view.addSubview(label)
                titles.append((label, map.starts[group] + map.title / 2 - middle.midY))
            }
        }
        // The one with more in a row is above.
        let above = sheets.filter { $0.key > columns }.min { $0.key < $1.key }?.value.view
        if let above { clip.insertSubview(view, belowSubview: above) } else { clip.addSubview(view) }
        return Sheet(view: view, photos: photos, titles: titles)
    }

    /// Photos that were never on screen come in while the fingers move.
    private func load() {
        guard loader == nil, !loading.isEmpty else { return }
        loader = Task { [weak self] in
            while let self, !Task.isCancelled, let (photo, _) = self.loading.first {
                let image = await self.touch.fetch(photo)?.upright
                guard !Task.isCancelled else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                for layer in self.loading.removeValue(forKey: photo) ?? [] { layer.contents = image }
                CATransaction.commit()
            }
            self?.loader = nil
        }
    }
}

private extension UIImage {
    /// A layer doesn't know about the direction that the camera was held in.
    var upright: CGImage? {
        guard imageOrientation != .up, size.width > 0 else { return cgImage }
        let side = min(1, 400 / max(size.width, size.height))
        let small = CGSize(width: size.width * side, height: size.height * side)
        return UIGraphicsImageRenderer(size: small).image { _ in draw(in: CGRect(origin: .zero, size: small)) }.cgImage
    }
}

/// Finds the scroll view around the grid, which SwiftUI doesn't hand out, and where the grid starts in it.
struct ScrollFinder: UIViewRepresentable {
    let touch: GridTouch

    func makeUIView(context: Context) -> Finder { Finder(touch) }
    func updateUIView(_ view: Finder, context: Context) {}

    final class Finder: UIView {
        private let touch: GridTouch

        init(_ touch: GridTouch) {
            self.touch = touch
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var view = superview
            while let next = view, !(next is UIScrollView) { view = next.superview }
            touch.found(view as? UIScrollView, by: self)
        }
    }
}
