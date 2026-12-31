import CameraKit
import SwiftUI
import UniformTypeIdentifiers

/// Where photos come from without a connected camera.
enum ImportSource: String, CaseIterable {
    case iPhone = "Add photos from this iPhone"
    case files = "Import from an SD card or Files"

    var symbol: String { self == .iPhone ? "photo.badge.plus" : "sdcard" }
}

/// A button as wide as the screen, for a card.
struct ActionRow: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title3).foregroundStyle(.tint).frame(width: 28).accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 54)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Every brand, with its series of cameras, and importing from a card.
struct AddScreen: View {
    let added: [Brand]
    let add: (Brand) -> Void
    /// Called just before this closes.
    let choose: (ImportSource) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(ImportSource.allCases, id: \.self) { source in
                        Button(source.rawValue.translated, systemImage: source.symbol) {
                            choose(source)
                            dismiss()
                        }
                    }
                } footer: {
                    Text("Cards work with photos from any camera, also from brands that come later. Connect a card reader to this iPhone first.")
                }
                Section {
                    ForEach(Offer.all) { offer in row(offer) }
                } header: {
                    Text("Connect a camera")
                } footer: {
                    Text("A tick means that it worked with a real camera of that series. Others with wifi may work too.")
                }
            }
            .navigationTitle("Add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } } }
        }
    }

    private func row(_ offer: Offer) -> some View {
        HStack(spacing: 12) {
            BrandLogo(name: offer.name, width: 64, height: 44).opacity(offer.brand == nil ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(offer.name).font(.body.weight(.medium))
                ForEach(offer.series) { series in line(series) }
            }
            Spacer(minLength: 0)
            if let brand = offer.brand {
                if added.contains(brand) {
                    Image(systemName: "checkmark").foregroundStyle(.secondary).accessibilityLabel("Added")
                } else {
                    Button("Add") {
                        add(brand)
                        dismiss()
                    }
                    .buttonStyle(.glassProminent)
                    .fixedSize()
                    .accessibilityLabel("Add \(offer.name)")
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func line(_ series: Series) -> some View {
        HStack(spacing: 5) {
            Text(series.name.translated)
            switch series.status {
            case .tested: Image(systemName: "checkmark.seal.fill").foregroundStyle(.tint).accessibilityLabel("Tested")
            case .untried: Text("Not tried yet").foregroundStyle(.secondary)
            case .soon: Text("Soon").foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(series.status == .soon ? .secondary : .primary)
        .accessibilityElement(children: .combine)
    }
}

/// The best known brands as small cards, for a home screen without cameras.
struct BrandGrid: View {
    let add: (Brand) -> Void
    /// For a brand that comes later: the full list also says what works until then.
    let showAll: () -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            ForEach(Offer.all.prefix(6)) { offer in
                Button { if let brand = offer.brand { add(brand) } else { showAll() } } label: {
                    VStack(spacing: 7) {
                        BrandLogo(name: offer.name, width: nil, height: 74).opacity(offer.brand == nil ? 0.4 : 1)
                        if offer.brand == nil {
                            Text("Soon").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(offer.brand == nil ? "\(offer.name), soon" : "Add \(offer.name)")
            }
        }
    }
}

/// Copies photos from a card or Files into the Library. The originals stay where they are.
@MainActor @Observable
final class FileImport {
    private(set) var progress: (done: Int, count: Int)?
    var message: String?
    private var task: Task<Void, Never>?
    private static let key = "imported"

    static let types: [UTType] = [.image, .rawImage, .movie]

    /// Shared photos that came while others were still being imported.
    private var waiting: [URL] = []

    /// Shared photos are often in Photos already. Those only join the Library, without a second copy.
    func start(_ files: [URL], areShared: Bool = false, library: LibraryModel, added: @escaping ([String]) -> Void) {
        guard !files.isEmpty else { return }
        guard task == nil else {
            if areShared { waiting += files }
            return
        }
        progress = (0, files.count)
        task = Task {
            var new = await run(files, areShared)
            while !waiting.isEmpty, message == nil {
                let more = waiting
                waiting = []
                progress = (0, more.count)
                new += await run(more, true)
            }
            waiting = []
            progress = nil
            task = nil
            library.reload()
            // With a message to read first, the photos wait in the Library.
            if message == nil { added(new) }
        }
    }

    func cancel() { task?.cancel() }

    /// Returns the new photos.
    private func run(_ files: [URL], _ areShared: Bool) async -> [String] {
        guard await PhotoLibrary.requestAccess() else {
            message = String(localized: "Allow \(appName) to use Photos in Settings, then import again.")
            return []
        }
        let opened = files.filter { $0.startAccessingSecurityScopedResource() }
        defer { for file in opened { file.stopAccessingSecurityScopedResource() } }
        var known = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
        var saved: [String] = []
        var (skipped, failed) = (0, 0)
        // iOS leaves copies of shared photos in the app's own folder.
        defer { if areShared { for file in files where file.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: file) } } }
        for group in joinedByName(files) {
            if Task.isCancelled { break }
            if areShared, PhotoLibrary.hasFullAccess, let known = await PhotoLibrary.original(of: group[0]) {
                do {
                    try await PhotoLibrary.include(known)
                    saved.append(known)
                } catch {
                    failed += 1
                }
                progress?.done += group.count
                continue
            }
            let marks = group.map(Self.mark)
            if !areShared, marks.allSatisfy(known.contains) {
                skipped += 1
            } else {
                do {
                    let camera = await PhotoLibrary.camera(of: group[0])
                    let new = try await PhotoLibrary.save(group, from: camera ?? "Other cameras", keepsOriginals: true)
                    known.formUnion(marks)
                    UserDefaults.standard.set(Array(known), forKey: Self.key)
                    saved.append(new)
                } catch {
                    failed += 1
                }
            }
            progress?.done += group.count
        }
        if !saved.isEmpty, failed == 0, !Task.isCancelled, PhotoLibrary.hasFullAccess { return saved }
        var parts = [String(localized: "\(saved.count) imported")]
        if skipped > 0 { parts.append(String(localized: "\(skipped) already here")) }
        if failed > 0 { parts.append(String(localized: "\(failed) refused by Photos")) }
        message = parts.joined(separator: ", ") + "."
        return saved
    }

    /// Cameras reuse names, so the size and date count too.
    private static func mark(_ file: URL) -> String {
        let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let date = values?.contentModificationDate.map { Int($0.timeIntervalSince1970) } ?? 0
        return "\(file.lastPathComponent)-\(values?.fileSize ?? 0)-\(date)"
    }
}
