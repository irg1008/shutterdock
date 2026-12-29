import SwiftUI

enum AppIcon: String, CaseIterable, Identifiable {
    case orange, light, dark, ocean

    var id: Self { self }
    var name: String { rawValue.capitalized }
    var preview: String { "IconPreview\(name)" }
    /// The name in the asset catalog. The orange icon is the app's normal one.
    var alternateName: String? { self == .orange ? nil : "AppIcon\(name)" }

    @MainActor static var current: AppIcon {
        allCases.first { $0.alternateName == UIApplication.shared.alternateIconName } ?? .orange
    }
}

struct AppIconPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var current = AppIcon.current
    @State private var failed = false

    var body: some View {
        NavigationStack {
            HStack(spacing: 12) {
                ForEach(AppIcon.allCases) { icon in
                    Button { choose(icon) } label: { label(icon) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(icon.name) icon")
                        .accessibilityAddTraits(icon == current ? .isSelected : [])
                }
            }
            .padding(.horizontal)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom) { Text(version).font(.footnote).foregroundStyle(.secondary) }
            .navigationTitle("App icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } } }
        }
        .presentationDetents([.height(290)])
        .alert("The icon couldn't be changed", isPresented: $failed) {}
    }

    private var version: String {
        let about = Bundle.main.infoDictionary
        return "ShutterDock \(about?["CFBundleShortVersionString"] ?? "") (\(about?["CFBundleVersion"] ?? ""))"
    }

    private func label(_ icon: AppIcon) -> some View {
        VStack(spacing: 10) {
            Image(icon.preview)
                .resizable()
                .aspectRatio(1, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 16))
                .padding(5)
                .overlay {
                    RoundedRectangle(cornerRadius: 21)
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
                try await UIApplication.shared.setAlternateIconName(icon.alternateName)
                current = icon
            } catch {
                failed = true
            }
        }
    }
}
