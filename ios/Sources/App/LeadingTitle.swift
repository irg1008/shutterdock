import SwiftUI

extension View {
    /// A large title that stays on the left. iOS moves its own to the middle while scrolling, wherever it has room.
    func leadingTitle(_ title: String, isOn: Bool = true) -> some View {
        toolbarTitleDisplayMode(.inline).toolbar {
            if isOn {
                ToolbarItem(placement: .topBarLeading) {
                    Text(title).font(.largeTitle.bold()).fixedSize().accessibilityAddTraits(.isHeader)
                }
                .sharedBackgroundVisibility(.hidden)
                // Takes the place of the title in the middle.
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
                    .sharedBackgroundVisibility(.hidden)
            }
        }
    }
}
