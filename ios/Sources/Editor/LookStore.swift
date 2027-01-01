import EditKit
import Foundation
import Observation

/// A ready-made set of colors: one that comes with the app, or a LUT in a .cube file.
struct Look: Identifiable, Hashable {
    let id: String
    let name: String
    /// Nil for the ones that come with the app.
    var file: URL?
    /// Nil for the user's own.
    var group: Group?

    enum Group: String, CaseIterable { case color = "Color", film = "Film", blackAndWhite = "Black and white", secret = "Secret" }
}

/// The looks to choose from. Imported and saved ones are plain .cube files, so other programs can use them.
@MainActor @Observable
final class LookStore {
    private(set) var looks: [Look] = []
    private var cubes: [String: Cube] = [:]
    private static let folder = URL.applicationSupportDirectory.appending(path: "Looks")

    private static let included: [(name: String, change: (inout ColorEdit) -> Void)] = [
        ("Vivid", { $0.vibrance = 0.5; $0.contrast = 0.25; $0.saturation = 0.1 }),
        ("Golden", { $0.warmth = 0.55; $0.shadows = 0.2; $0.vibrance = 0.2 }),
        ("Cool", { $0.warmth = -0.45; $0.contrast = 0.15 }),
        ("Soft", { $0.contrast = -0.4; $0.saturation = -0.2; $0.shadows = 0.35 }),
        ("Mono", { $0.saturation = -1; $0.contrast = 0.15 }),
        ("Noir", { $0.saturation = -1; $0.contrast = 0.8; $0.shadows = -0.3 }),
    ]

    /// Hidden until found. More can join, each with its own hiding place.
    enum Secret: String, CaseIterable {
        case rainbow = "Rainbow"

        var id: String { "secret:" + rawValue }
        var cube: Cube {
            switch self {
            case .rainbow: .rainbow
            }
        }
    }

    private static let film = "film:"
    private static let foundKey = "foundSecrets"

    func unlock(_ secret: Secret) {
        let found = UserDefaults.standard.stringArray(forKey: Self.foundKey) ?? []
        guard !found.contains(secret.rawValue) else { return }
        UserDefaults.standard.set(found + [secret.rawValue], forKey: Self.foundKey)
        reload()
    }

    init() { reload() }

    private func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        let own = files.filter { $0.pathExtension.lowercased() == "cube" }
            .map { Look(id: "file:" + $0.lastPathComponent, name: $0.deletingPathExtension().lastPathComponent, file: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        looks = own + Self.included.map {
            Look(id: "app:" + $0.name, name: $0.name, group: ["Mono", "Noir"].contains($0.name) ? .blackAndWhite : .color)
        }
        if ProStore.isIncluded { looks += FilmLook.allCases.map { Look(id: Self.film + $0.rawValue, name: $0.rawValue, group: .film) } }
        let found = UserDefaults.standard.stringArray(forKey: Self.foundKey) ?? []
        looks += Secret.allCases.filter { found.contains($0.rawValue) }.map { Look(id: $0.id, name: $0.rawValue, group: .secret) }
    }

    func cube(_ id: String) -> Cube? {
        if let known = cubes[id] { return known }
        // Also while hidden, since a photo edited with it can come from another iPhone.
        if let secret = Secret.allCases.first(where: { $0.id == id }) { return secret.cube }
        // The same goes for the ones of Pro.
        if id.hasPrefix(Self.film) {
            cubes[id] = FilmLook(rawValue: String(id.dropFirst(Self.film.count)))?.cube
            return cubes[id]
        }
        guard let look = looks.first(where: { $0.id == id }) else { return nil }
        if let file = look.file {
            cubes[id] = (try? String(contentsOf: file, encoding: .utf8)).flatMap { try? Cube(text: $0) }
        } else if let change = Self.included.first(where: { "app:" + $0.name == id })?.change {
            var color = ColorEdit()
            change(&color)
            cubes[id] = Cube(color)
        }
        return cubes[id]
    }

    /// Returns the new look's id.
    func importLook(from file: URL) async throws -> String {
        let isOpen = file.startAccessingSecurityScopedResource()
        defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: file)
        // Some programs write names in older encodings.
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        _ = try await Task.detached { try Cube(text: text) }.value
        let name = file.deletingPathExtension().lastPathComponent
        // The same file again, so it's here already.
        if let same = looks.first(where: { $0.name == name && $0.file != nil }), let known = same.file, (try? String(contentsOf: known, encoding: .utf8)) == text {
            return same.id
        }
        return try write(text, named: name)
    }

    /// Returns the new looks' ids, and the names of files that aren't looks.
    func importLooks(from files: [URL]) async -> (ids: [String], failed: [String]) {
        var (ids, failed): ([String], [String]) = ([], [])
        for file in files {
            if let id = try? await importLook(from: file) { ids.append(id) } else { failed.append(file.lastPathComponent) }
        }
        return (ids, failed)
    }

    /// What to say after several, or after files from outside of the editor.
    static func report(_ result: (ids: [String], failed: [String])) -> String {
        var lines: [String] = []
        if !result.ids.isEmpty { lines.append(String(localized: "Looks added: \(result.ids.count). They are in the editor, under My looks.")) }
        if !result.failed.isEmpty { lines.append(String(localized: "Not a complete .cube LUT: \(result.failed.formatted(.list(type: .and))).")) }
        return lines.joined(separator: "\n")
    }

    @discardableResult
    func save(_ cube: Cube, named name: String) throws -> String { try write(cube.text(title: name), named: name) }

    func delete(_ look: Look) throws {
        guard let file = look.file else { return }
        try FileManager.default.removeItem(at: file)
        cubes[look.id] = nil
        reload()
    }

    private func write(_ text: String, named name: String) throws -> String {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let safe = name.replacing(/[\/:\\]/, with: "-").trimmingCharacters(in: .whitespaces.union(["."]))
        let base = safe.isEmpty ? "Look" : safe
        var file = Self.folder.appending(path: base + ".cube")
        var number = 2
        while FileManager.default.fileExists(atPath: file.path) {
            file = Self.folder.appending(path: "\(base) \(number).cube")
            number += 1
        }
        try text.write(to: file, atomically: true, encoding: .utf8)
        reload()
        return "file:" + file.lastPathComponent
    }
}
