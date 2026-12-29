import SwiftUI

/// The large title at the start of a page. It scrolls away with the rest.
struct PageTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.largeTitle.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

extension ScrollView {
    /// Shows the title small and on the left of the bar once the page's own is out of sight.
    /// iOS would put it in the middle, wherever it has room.
    func leadingTitle(_ title: String, isOn: Bool = true) -> some View { modifier(LeadingTitle(title: title, isOn: isOn)) }
}

private struct LeadingTitle: ViewModifier {
    let title: String
    let isOn: Bool
    @State private var isScrolled = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 40 } action: { _, new in
                withAnimation(.snappy(duration: 0.2)) { isScrolled = new }
            }
            .toolbar {
                if isOn {
                    // Gone rather than see-through, since VoiceOver would still read it.
                    if isScrolled {
                        ToolbarItem(placement: .topBarLeading) { Text(title).font(.headline).fixedSize() }
                            .sharedBackgroundVisibility(.hidden)
                    }
                    // Takes the place of the title in the middle.
                    ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
                        .sharedBackgroundVisibility(.hidden)
                }
            }
    }
}
