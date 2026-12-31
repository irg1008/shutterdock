import SwiftUI

/// Lets a finger drag a message down and out of the way.
struct SwipeAway: ViewModifier {
    var isOn = true
    let close: () -> Void
    @State private var way = 0.0
    @State private var closes = 0

    func body(content: Content) -> some View {
        content
            // Also where the message is empty, which would let the finger through to the photos below.
            .contentShape(.rect)
            .offset(y: way)
            .opacity(1 - min(0.7, max(0, way) / 250))
            // Buttons inside keep working, since a tap doesn't move.
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { drag in
                        // Up leads nowhere, so it gives way just a little.
                        let y = drag.translation.height
                        way = y < 0 ? y / 6 : y
                    }
                    .onEnded { drag in
                        // There is little room below it.
                        guard way > 15, drag.predictedEndTranslation.height > 45 else {
                            return withAnimation(.spring(duration: 0.35, bounce: 0.3)) { way = 0 }
                        }
                        closes += 1
                        withAnimation(.easeOut(duration: 0.2)) {
                            way = 200
                        } completion: {
                            close()
                            way = 0
                        }
                    },
                isEnabled: isOn
            )
            .sensoryFeedback(.impact(weight: .light), trigger: closes)
            .accessibilityAction(.escape) { if isOn { close() } }
    }
}
