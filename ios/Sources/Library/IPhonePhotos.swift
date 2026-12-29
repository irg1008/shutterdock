import PhotosUI
import SwiftUI

extension View {
    /// Apple's own photo picker. What is chosen joins the Library without making a second copy of it.
    func iPhonePhotosPicker(isPresented: Binding<Bool>, opensSingle: Bool) -> some View {
        modifier(IPhonePhotosPicker(isPresented: isPresented, opensSingle: opensSingle))
    }
}

private struct IPhonePhotosPicker: ViewModifier {
    @Environment(LibraryModel.self) private var library
    @Binding var isPresented: Bool
    /// Shows a photo that was chosen alone, since an old one lands far down in the Library.
    let opensSingle: Bool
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
        if opensSingle, photos.count == 1 { library.opens = photos[0] }
        library.reload()
        if library.opens == nil {
            message = String(localized: "\(countText(photos.count, videos: 0)) added to your Library, sorted by the date taken.")
        }
    }
}
