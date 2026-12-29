import SwiftUI

/// Resizes the photos of a grid while two fingers pinch. The photos follow the fingers, and the one between them stays there.
///
/// The number in a row can only be whole. In between, the grid of the larger number is scaled up, so that it always fills
/// the width. Where one number takes over from another, the photos have the same size in both, and one fades into the other.
@MainActor @Observable
final class GridZoom {
    private(set) var scale = 1.0
    /// What stays in place, in the grid.
    private(set) var center = CGPoint.zero

    /// Titles would grow and shrink with the photos.
    var titleOpacity: Double { max(0, 1 - abs(scale - 1) * 5) }

    @ObservationIgnored private var layout = PhotosPerRow.usual
    @ObservationIgnored private var start = 3.0
    /// How many would fit now, with fractions.
    @ObservationIgnored private var fitting = 3.0
    @ObservationIgnored private var finger = CGPoint.zero
    /// The start of the grid is on screen, with other things above it. Then the grid grows downward, and nothing scrolls.
    @ObservationIgnored private var isAtTop = false
    @ObservationIgnored private var phase = Phase.resting
    @ObservationIgnored private var isSwitching = false
    @ObservationIgnored private var cover: (view: UIView, fitting: Double)?
    private enum Phase { case resting, pinching, settling }

    struct Page {
        let touch: GridTouch
        let show: (Int) -> Void
        /// Brings a photo to a height of the page, from 0 to 1.
        let scroll: (String, Double) -> Void
    }

    func begin(_ count: Int, at finger: CGPoint, on page: Page) {
        guard phase == .resting else { return }
        phase = .pinching
        (layout, start, fitting, self.finger) = (count, Double(count), Double(count), finger)
        let grid = page.touch.grid
        isAtTop = grid.minY > -1
        center = CGPoint(x: finger.x - grid.minX, y: isAtTop ? 0 : finger.y - grid.minY)
        // Otherwise the same two fingers also scroll.
        page.touch.scroll?.panGestureRecognizer.isEnabled = false
    }

    /// The scale of the fingers since the pinch began.
    func change(_ pinch: Double, on page: Page) {
        guard phase == .pinching else { return }
        let (least, most) = (Double(PhotosPerRow.choices.lowerBound), Double(PhotosPerRow.choices.upperBound))
        let wanted = start / max(0.1, pinch)
        // Gives way a little past the ends.
        fitting = wanted < least ? least - (least - wanted) * 0.3 : wanted > most ? most + min(0.4, (wanted - most) * 0.15) : wanted
        update(on: page)
    }

    func end(on page: Page) {
        guard phase == .pinching else { return }
        phase = .settling
        page.touch.scroll?.panGestureRecognizer.isEnabled = true
        if !isSwitching { settle(on: page) }
    }

    private func update(on page: Page) {
        guard !isSwitching else { return }
        var next = layout
        // A short way past a whole number, so that a finger that trembles doesn't switch back and forth.
        if fitting > Double(layout) + 0.05 { next = Int(fitting.rounded(.up)) }
        if fitting <= Double(layout) - 1 { next = Int(fitting.rounded(.up)) }
        next = min(max(next, PhotosPerRow.choices.lowerBound), PhotosPerRow.choices.upperBound)
        if next != layout { return change(to: next, on: page) }
        scale = Double(layout) / fitting
        if let cover { cover.view.transform = CGAffineTransform(scaleX: cover.fitting / fitting, y: cover.fitting / fitting) }
    }

    private func settle(on page: Page) {
        let target = min(max(Int(fitting.rounded()), PhotosPerRow.choices.lowerBound), PhotosPerRow.choices.upperBound)
        withAnimation(.smooth(duration: 0.25)) {
            scale = Double(layout) / Double(target)
        } completion: { [self] in
            fitting = Double(target)
            if target == layout { phase = .resting } else { change(to: target, on: page) }
        }
    }

    /// Lays the photos out anew behind a picture of how they were, which then fades.
    private func change(to next: Int, on page: Page) {
        let touch = page.touch
        let held = isAtTop ? nil : touch.photo(near: center)
        let before = held.flatMap { touch.frame(of: $0) }
        let mark = touch.placed
        coverUp(touch.scroll, touch.grid)
        isSwitching = true
        layout = next
        scale = Double(next) / fitting
        page.show(next)
        if let held, let scroll = touch.scroll { page.scroll(held, min(1, max(0, finger.y / max(1, scroll.bounds.height)))) }
        Task {
            // The new places arrive with the next frames.
            for turn in 0..<10 {
                try? await Task.sleep(for: .milliseconds(16))
                if turn > 1, held.map({ touch.isPlaced($0, since: mark) }) ?? true { break }
            }
            if let held, let before, let now = touch.frame(of: held), let scroll = touch.scroll {
                // The same spot of the same photo goes back under the fingers.
                center.y = now.minY + (center.y - before.minY) / max(1, before.height) * now.height
                let inset = scroll.adjustedContentInset
                let end = max(-inset.top, scroll.contentSize.height + inset.bottom - scroll.bounds.height)
                let wanted = scroll.contentOffset.y + touch.grid.minY + center.y - finger.y
                scroll.contentOffset.y = min(max(wanted, -inset.top), end)
            }
            isSwitching = false
            uncover()
            switch phase {
            case .pinching: update(on: page)
            case .settling: if fitting == Double(layout) { phase = .resting } else { settle(on: page) }
            case .resting: break
            }
        }
    }

    private func coverUp(_ scroll: UIScrollView?, _ page: CGRect) {
        cover?.view.removeFromSuperview()
        cover = nil
        guard let scroll, let parent = scroll.superview, let picture = scroll.snapshotView(afterScreenUpdates: false) else { return }
        // Below the bars, which are above the list.
        parent.insertSubview(picture, aboveSubview: scroll)
        picture.isUserInteractionEnabled = false
        let size = scroll.bounds.size
        let place = isAtTop ? CGPoint(x: finger.x, y: max(0, page.minY)) : finger
        picture.layer.anchorPoint = CGPoint(x: place.x / max(1, size.width), y: place.y / max(1, size.height))
        picture.frame = scroll.frame
        cover = (picture, fitting)
    }

    private func uncover() {
        guard let view = cover?.view else { return }
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) { view.alpha = 0 } completion: { [self] _ in
            view.removeFromSuperview()
            if cover?.view === view { cover = nil }
        }
    }
}

/// Finds the scroll view around the grid, which SwiftUI doesn't hand out.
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
            touch.scroll = view as? UIScrollView
        }
    }
}
