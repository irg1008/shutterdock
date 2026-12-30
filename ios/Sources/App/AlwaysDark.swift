import SwiftUI

extension View {
    /// Photos and videos are judged on black. `preferredColorScheme` alone also turns the screen behind dark, which shows
    /// for a moment before this one covers it.
    func alwaysDark() -> some View { modifier(AlwaysDark()) }
}

private struct AlwaysDark: ViewModifier {
    @State private var covers = false

    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, .dark)
            .background { DarkScreen() }
            .presentationBackground(.black)
            // For the sheets and questions that open from here.
            .preferredColorScheme(covers ? .dark : nil)
            .task {
                try? await Task.sleep(for: .seconds(0.7))
                covers = true
            }
    }
}

/// Darkens the bars too, but only of the screen it's on, before that one shows.
private struct DarkScreen: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder, context: Context) {}

    final class Finder: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var next = self.next
            while let responder = next, !(responder is UIViewController) { next = responder.next }
            guard var screen = next as? UIViewController else { return }
            while let parent = screen.parent { screen = parent }
            if screen.presentingViewController != nil { screen.overrideUserInterfaceStyle = .dark }
        }
    }
}
