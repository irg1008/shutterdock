import SwiftUI

enum AppIcon: String, CaseIterable, Identifiable {
    case dark, light, orange

    var id: Self { self }
    var name: String { rawValue.capitalized }
    var preview: String { "IconPreview\(name)" }
    /// The name in the asset catalog. The dark icon is the app's normal one.
    var alternateName: String? { self == .dark ? nil : "AppIcon\(name)" }

    @MainActor static var current: AppIcon {
        allCases.first { $0.alternateName == UIApplication.shared.alternateIconName } ?? .dark
    }

    /// Changes the icon without the message iOS shows about it.
    /// Apple doesn't document this call, so use only `setAlternateIconName` in an App Store version.
    @MainActor func use() async throws {
        typealias Done = @convention(block) @Sendable (NSError?) -> Void
        typealias Change = @convention(c) (NSObject, Selector, NSString?, @escaping Done) -> Void
        let app = UIApplication.shared
        let selector = NSSelectorFromString("_setAlternateIconName:completionHandler:")
        guard app.responds(to: selector), let method = app.method(for: selector) else {
            return try await app.setAlternateIconName(alternateName)
        }
        let change = unsafeBitCast(method, to: Change.self)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            change(app, selector, alternateName as NSString?) { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
    }
}

struct AppIconPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var current = AppIcon.current
    @State private var failed = false

    var body: some View {
        NavigationStack {
            HStack(spacing: 20) {
                ForEach(AppIcon.allCases) { icon in
                    Button { choose(icon) } label: { label(icon) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(icon.name) icon")
                        .accessibilityAddTraits(icon == current ? .isSelected : [])
                }
            }
            .padding(.horizontal)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("App icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } } }
        }
        .presentationDetents([.height(260)])
        .alert("The icon couldn't be changed", isPresented: $failed) {}
    }

    private func label(_ icon: AppIcon) -> some View {
        VStack(spacing: 10) {
            Image(icon.preview)
                .resizable()
                .aspectRatio(1, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 22))
                .padding(5)
                .overlay {
                    RoundedRectangle(cornerRadius: 27)
                        .strokeBorder(.tint, lineWidth: 3)
                        .opacity(icon == current ? 1 : 0)
                }
            Text(icon.name)
                .font(.subheadline.weight(icon == current ? .semibold : .regular))
        }
        .contentShape(.rect)
    }

    private func choose(_ icon: AppIcon) {
        guard icon != current else { return }
        Task {
            do {
                try await icon.use()
                current = icon
            } catch {
                failed = true
            }
        }
    }
}
