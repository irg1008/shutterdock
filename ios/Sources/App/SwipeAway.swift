import SwiftUI

/// Lets a finger drag a message out of the way, down or to a side, as with a notification.
struct SwipeAway: ViewModifier {
    var isOn = true
    let close: () -> Void
    @State private var way = CGSize.zero
    @State private var closes = 0

    private var distance: Double { max(way.height, abs(way.width)) }

    func body(content: Content) -> some View {
        content
            // Also where the message is empty, which would let the finger through to the photos below.
            .contentShape(.rect)
            .offset(way)
            .opacity(1 - min(0.7, max(0, distance) / 250))
            // Buttons inside keep working, since a tap doesn't move.
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { drag in
                        // Only one way at a time. Up leads nowhere, so it gives way just a little.
                        let (x, y) = (drag.translation.width, drag.translation.height)
                        way = abs(x) > abs(y) ? CGSize(width: x, height: 0) : CGSize(width: 0, height: y < 0 ? y / 6 : y)
                    }
                    .onEnded { drag in
                        let end = drag.predictedEndTranslation
                        let isSideways = way.width != 0
                        // There is little room below it.
                        guard distance > 15, (isSideways ? abs(end.width) > 90 : end.height > 45) else {
                            return withAnimation(.spring(duration: 0.35, bounce: 0.3)) { way = .zero }
                        }
                        closes += 1
                        withAnimation(.easeOut(duration: 0.2)) {
                            way = isSideways ? CGSize(width: way.width < 0 ? -500 : 500, height: 0) : CGSize(width: 0, height: 200)
                        } completion: {
                            close()
                            way = .zero
                        }
                    },
                isEnabled: isOn
            )
            .sensoryFeedback(.impact(weight: .light), trigger: closes)
            .accessibilityAction(.escape) { if isOn { close() } }
    }
}
