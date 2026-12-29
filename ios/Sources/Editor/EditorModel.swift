import CoreImage
import EditKit
import Photos
import SwiftUI

@MainActor @Observable
final class EditorModel {
    enum Phase: Equatable { case opening, ready, saving, failed(String) }

    let looks: LookStore
    private let log: EditLog
    private(set) var phase = Phase.opening
    private(set) var picture: CGImage?
    private(set) var before: CGImage?
    private(set) var samples: [String: CGImage] = [:]
    private(set) var isChanged = false
    /// The camera and its settings, for the frame.
    private(set) var caption: Frame.Caption?
    var problem: String?
    var edit = PhotoEdit() {
        didSet { if edit != oldValue { draw() } }
    }

    /// Turned off for a moment to compare, with the values to go back to.
    private(set) var paused: [WritableKeyPath<PhotoEdit, Double>: Double] = [:]

    func togglePause(_ path: WritableKeyPath<PhotoEdit, Double>) {
        if let value = paused.removeValue(forKey: path) {
            edit[keyPath: path] = value
        } else if edit[keyPath: path] != 0 {
            paused[path] = edit[keyPath: path]
            edit[keyPath: path] = 0
        }
    }

    func set(_ path: WritableKeyPath<PhotoEdit, Double>, to value: Double) {
        // A slider can report the same number again while it is being tapped.
        guard value != edit[keyPath: path] else { return }
        paused[path] = nil
        edit[keyPath: path] = value
    }

    func pick(_ look: String?) {
        if let strength = paused.removeValue(forKey: \.strength) { edit.strength = strength }
        edit.look = look
    }

    func clear() {
        paused = [:]
        edit = PhotoEdit()
    }

    /// The frame goes around what is kept, so it's hidden while choosing that.
    var isCropping = false {
        didSet { if edit.frame != Frame() { draw() } }
    }

    private var shown: PhotoEdit {
        var shown = edit
        if isCropping { shown.frame = Frame() }
        return shown
    }

    private var opened = PhotoEdit()
    private var source: PhotoSource?
    private var small: CIImage?
    private var drawing: Task<Void, Never>?
    private var cube: (color: ColorEdit, look: String?, strength: Double, value: Cube)?
    private let context = CIContext()

    init(looks: LookStore, log: EditLog) {
        self.looks = looks
        self.log = log
    }

    var hasChanges: Bool { edit != opened }

    /// The photo's shape after quarter turns.
    var shape: Double {
        guard let extent = small?.extent, extent.height > 0 else { return 1.5 }
        return edit.crop.turns % 2 == 0 ? extent.width / extent.height : extent.height / extent.width
    }

    func open(_ asset: PHAsset) async {
        guard source == nil else { return }
        guard let source = await PhotoSource.open(asset) else {
            phase = .failed("Photos couldn't open this photo.")
            return
        }
        let context = self.context
        // Keeps the finished pixels, so that sliders don't read the file again.
        let small = await Task.detached { () -> CIImage? in
            guard let image = source.image(longestSide: 2200),
                let pixels = context.createCGImage(image, from: image.extent)
            else { return nil }
            return CIImage(cgImage: pixels)
        }.value
        guard let small else {
            phase = .failed("This iPhone can't open this photo's file.")
            return
        }
        self.source = source
        self.small = small
        isChanged = source.isChanged
        opened = source.edit ?? PhotoEdit()
        if let look = opened.look, looks.cube(look) == nil {
            problem = "The look used last time was deleted, so it's not shown."
            opened.look = nil
        }
        edit = opened
        before = await Self.render(PhotoEdit(), small, Cube(ColorEdit()), context)
        phase = .ready
        draw()
        if let details = await PhotoLibrary.details(of: asset.localIdentifier), details.camera != nil || !details.summary.isEmpty {
            caption = Frame.Caption(title: details.camera ?? "", line: details.summary.joined(separator: "   "))
        }
        await loadSamples()
    }

    func loadSamples() async {
        guard let small else { return }
        let tiny = small.fitted(to: 200)
        for look in looks.looks where samples[look.id] == nil {
            guard let cube = looks.cube(look.id) else { continue }
            samples[look.id] = await Self.render(PhotoEdit(), tiny, cube, context)
        }
    }

    /// Draws the newest change, and skips the ones it can't keep up with.
    private func draw() {
        guard drawing == nil, let small else { return }
        drawing = Task {
            var drawn: PhotoEdit?
            while drawn != shown {
                let now = shown
                let cube = await currentCube()
                if let image = await Self.render(now, small, cube, context) { picture = image }
                drawn = now
            }
            drawing = nil
        }
    }

    /// The colors of this edit as one table.
    func currentCube() async -> Cube {
        let (color, look, strength) = (edit.color, edit.look, edit.strength)
        if let cube, cube.color == color, cube.look == look, cube.strength == strength { return cube.value }
        let base = look.flatMap(looks.cube)
        let value = await Task.detached(priority: .userInitiated) { Cube(color, look: base, strength: strength) }.value
        cube = (color, look, strength, value)
        return value
    }

    nonisolated private static func render(
        _ edit: PhotoEdit, _ image: CIImage, _ cube: Cube, _ context: CIContext
    ) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            let result = edit.apply(to: image, cube: cube)
            return context.createCGImage(result, from: result.extent)
        }.value
    }

    /// Returns whether it worked.
    func save(asCopy: Bool) async -> Bool {
        guard let source else { return false }
        let (edit, cube, context) = (self.edit, await currentCube(), self.context)
        return await run {
            if asCopy {
                let copy = try await source.saveCopy(edit, cube: cube, with: context)
                await self.log.add(copy, edit.summary)
            } else if edit == PhotoEdit(), source.isChanged {
                try await source.revert()
            } else {
                try await source.save(edit, cube: cube, with: context)
                await self.log.add(source.asset.localIdentifier, edit.summary)
            }
        }
    }

    func revert() async -> Bool {
        guard let source else { return false }
        return await run { try await source.revert() }
    }

    private func run(_ work: @escaping @Sendable () async throws -> Void) async -> Bool {
        phase = .saving
        defer { phase = .ready }
        do {
            try await Task.detached(operation: work).value
            return true
        } catch {
            // Photos asks before changing a photo, and saying no isn't a problem.
            if (error as? PHPhotosError)?.code != .userCancelled { problem = error.localizedDescription }
            return false
        }
    }
}
