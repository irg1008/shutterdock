import SwiftUI

/// A floating bar for work on many photos, with a button to stop it.
struct WorkProgress: View {
    let title: LocalizedStringKey
    let stopTitle: LocalizedStringKey
    let done: Int
    let count: Int
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.subheadline.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText())
                ProgressView(value: Double(done), total: Double(count))
            }
            Button(stopTitle, systemImage: "xmark", action: stop)
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .controlSize(.large)
        }
        .animation(.snappy, value: done)
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
        .padding(.horizontal)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
