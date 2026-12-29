import SwiftUI

/// One of a few choices in a row: plain text, with a soft shape behind the chosen one. The same in every tool of the editor.
struct ChoiceButton: View {
    let name: String
    var symbol: String?
    let isOn: Bool
    let pick: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button { withAnimation(.snappy) { pick() } } label: {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol) }
                Text(name.translated)
            }
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .foregroundStyle(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .background { if isOn { Capsule().fill(.fill.secondary) } }
            .padding(.vertical, 5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        // Easier to hit than it looks, without taking more room.
        .padding(.vertical, -5)
        .accessibilityLabel(name.translated)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
