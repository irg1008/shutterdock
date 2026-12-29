import PhotosUI
import SwiftUI

extension View {
    /// Apple's own photo picker. What is chosen joins the Library without making a second copy of it, and opens there.
    func iPhonePhotosPicker(isPresented: Binding<Bool>) -> some View {
        modifier(IPhonePhotosPicker(isPresented: isPresented))
    }
}

private struct IPhonePhotosPicker: ViewModifier {
    @Environment(LibraryModel.self) private var library
    @Binding var isPresented: Bool
    @State private var picked: [PhotosPickerItem] = []
    @State private var message: String?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $isPresented, selection: $picked, matching: .any(of: [.images, .videos]), photoLibrary: .shared())
            .onChange(of: picked) {
                guard !picked.isEmpty else { return }
                let photos = picked.compactMap(\.itemIdentifier)
                picked = []
                Task { await add(photos) }
            }
            .alert("iPhone photos", isPresented: Binding { message != nil } set: { _ in message = nil }) {
                Button("OK") {}
            } message: {
                Text(message ?? "")
            }
    }

    private func add(_ photos: [String]) async {
        _ = await PhotoLibrary.requestAccess()
        guard PhotoLibrary.hasFullAccess else {
            message = String(localized: "Allow \(appName) full access to Photos in Settings, then try again.")
            return
        }
        do {
            try await PhotoLibrary.addFromIPhone(photos)
        } catch {
            message = error.localizedDescription
            return
        }
        library.show(photos)
    }
}
