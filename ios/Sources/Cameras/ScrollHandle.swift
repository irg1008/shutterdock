import SwiftUI

/// How far a long grid is scrolled.
@MainActor @Observable
final class GridScroll {
    /// From 0 to 1.
    fileprivate(set) var share = 0.0
    /// Short lists keep the usual indicator.
    fileprivate(set) var isLong = false
    fileprivate(set) var isShown = false
    fileprivate(set) var isHeld = false
    @ObservationIgnored private var hiding: Task<Void, Never>?

    struct State: Equatable {
        let share: Double
        let isLong: Bool

        init(_ scroll: ScrollGeometry) {
            let way = scroll.contentSize.height + scroll.contentInsets.top + scroll.contentInsets.bottom - scroll.containerSize.height
            share = way > 0 ? min(1, max(0, (scroll.contentOffset.y + scroll.contentInsets.top) / way)) : 0
            isLong = scroll.contentSize.height > scroll.containerSize.height * 2
        }
    }

    fileprivate func update(_ state: State) {
        if isLong != state.isLong { isLong = state.isLong }
        // While held it stays under the finger, also when the list gets longer meanwhile.
        guard !isHeld else { return }
        share = state.share
        if isLong { show() }
    }

    private static let stay: Duration = {
        #if DEBUG
        // A test can't be as quick as a finger.
        if ProcessInfo.processInfo.environment["SLOW_HANDLE"] != nil { return .seconds(20) }
        #endif
        return .seconds(1.5)
    }()

    private func show() {
        if !isShown { withAnimation(.easeOut(duration: 0.15)) { isShown = true } }
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: Self.stay)
            if !Task.isCancelled, !isHeld { withAnimation(.easeIn(duration: 0.3)) { isShown = false } }
        }
    }

    fileprivate func hold() {
        guard !isHeld else { return }
        withAnimation(.snappy(duration: 0.2)) { isHeld = true }
    }

    fileprivate func drag(to share: Double, _ scroll: UIScrollView?) {
        self.share = min(1, max(0, share))
        guard let scroll else { return }
        let inset = scroll.adjustedContentInset
        let way = scroll.contentSize.height + inset.top + inset.bottom - scroll.bounds.height
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: -inset.top + max(0, way) * self.share), animated: false)
    }

    fileprivate func release() {
        withAnimation(.snappy(duration: 0.2)) { isHeld = false }
        show()
    }
}

/// Shows while the grid scrolls. Dragging it goes through all photos fast, with the day or group beside it, unless its title shows.
struct ScrollHandle: ViewModifier {
    let touch: GridTouch
    @State private var state = GridScroll()

    func body(content: Content) -> some View {
        content
            .scrollIndicators(state.isLong ? .hidden : .automatic)
            .onScrollGeometryChange(for: GridScroll.State.self) { GridScroll.State($0) } action: { _, new in state.update(new) }
            .overlay { Handle(state: state, touch: touch) }
    }

    /// On its own, so that scrolling doesn't draw the grid anew.
    private struct Handle: View {
        let state: GridScroll
        let touch: GridTouch
        @State private var grabbed: Double?
        @State private var section: GridSection?

        private static let height = 56.0

        var body: some View {
            GeometryReader { space in
                let way = max(1, space.size.height - Self.height)
                if state.isLong, state.isShown {
                    HStack(spacing: 14) {
                        if state.isHeld, let section, !section.showsTitle {
                            Text(section.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .frame(height: 38)
                                .glassEffect()
                                .allowsHitTesting(false)
                                .transition(.opacity)
                        }
                        Capsule()
                            .fill(state.isHeld ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                            .frame(width: state.isHeld ? 8 : 5, height: Self.height - 8)
                            .padding(.trailing, 4)
                            // Wider than it looks, for a finger.
                            .frame(width: 32, height: Self.height, alignment: .trailing)
                            .contentShape(.rect)
                            .gesture(
                                DragGesture(minimumDistance: 0, coordinateSpace: .named("handle"))
                                    .onChanged { drag in
                                        let start = grabbed ?? drag.startLocation.y - state.share * way
                                        grabbed = start
                                        state.hold()
                                        state.drag(to: (drag.location.y - start) / way, touch.scroll)
                                        section = touch.section(beside: state.share * way + Self.height / 2)
                                    }
                                    .onEnded { _ in
                                        grabbed = nil
                                        state.release()
                                    }
                            )
                            .accessibilityElement()
                            .accessibilityLabel("Scroll handle")
                            .accessibilityValue(section?.name ?? state.share.formatted(.percent.precision(.fractionLength(0))))
                            .accessibilityAdjustableAction { direction in
                                state.drag(to: state.share + (direction == .increment ? 0.1 : -0.1), touch.scroll)
                                section = touch.section(beside: state.share * way + Self.height / 2)
                            }
                    }
                    .frame(width: space.size.width, height: Self.height, alignment: .trailing)
                    .animation(.easeOut(duration: 0.15), value: section?.showsTitle)
                    .offset(y: state.share * way)
                    .transition(.opacity)
                }
            }
            .coordinateSpace(.named("handle"))
            .sensoryFeedback(.impact(weight: .light), trigger: state.isHeld) { _, new in new }
            .sensoryFeedback(.selection, trigger: section?.name)
        }
    }
}
