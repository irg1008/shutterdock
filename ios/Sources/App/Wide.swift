import SwiftUI

/// The open display of an iPhone Duo has room for two things at once. Everything else, the closed one included, shows one.
extension EnvironmentValues {
    /// Goes by the room there is and not by the device, so it also fits a window next to another app.
    /// A large iPhone on its side is regular in width only.
    var isWide: Bool { horizontalSizeClass == .regular && verticalSizeClass == .regular }
}

extension View {
    /// How wide the left half is up to the fold, which runs through the middle of the whole display and not of the safe part.
    func measuresHalf(_ half: Binding<Double>) -> some View {
        onGeometryChange(for: Double.self) { space in
            let sides = space.safeAreaInsets
            return ((space.size.width + sides.leading + sides.trailing) / 2 - sides.leading).rounded()
        } action: { half.wrappedValue = $0 }
    }

    /// Only the open display turns with the phone.
    func turnsWhenWide() -> some View { modifier(TurnsWhenWide()) }
}

private struct TurnsWhenWide: ViewModifier {
    @Environment(\.isWide) private var isWide

    func body(content: Content) -> some View {
        content.onChange(of: isWide, initial: true) {
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
    }
}

/// Two halves with the fold between them: side by side, or one above the other when the display is taller than wide.
struct Halves<First: View, Second: View>: View {
    @ViewBuilder let first: First
    /// Gets whether it's the lower half, and how much room the bar beside it takes.
    @ViewBuilder let second: (Bool, Double) -> Second

    var body: some View {
        GeometryReader { space in
            let (size, covered) = (space.size, space.safeAreaInsets)
            let (width, height) = (size.width + covered.leading + covered.trailing, size.height + covered.top + covered.bottom)
            let isTall = height > width
            let layout = isTall ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                first.frame(width: isTall ? size.width : max(0, width / 2 - covered.leading), height: isTall ? max(0, height / 2 - covered.top) : size.height)
                second(isTall, covered.trailing).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// A button of a bar that shows its name. At the side of an iPhone Duo there is only room for the symbol.
struct NamedLabel: View {
    let name: LocalizedStringKey
    let symbol: String

    var body: some View { Label(name, systemImage: symbol).labelStyle(.titleOnly) }
}
