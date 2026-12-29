import CoreImage
import EditKit
import Photos
import SwiftUI

@MainActor @Observable
final class EditorModel {
    struct Whole: Sendable {
        let sharp: CGImage
        let blurred: CGImage
        var size: CGSize { CGSize(width: sharp.width, height: sharp.height) }
    }

    enum Phase: Equatable { case opening, ready, saving, failed(String) }

    let looks: LookStore
    private let log: EditLog
    private(set) var phase = Phase.opening
    private(set) var picture: CGImage?
    private(set) var before: CGImage?
    /// All of the photo with its colors, while choosing which part to keep.
    private(set) var whole: Whole?
    private(set) var samples: [String: CGImage] = [:]
    /// What each lens effect does to this photo.
    private(set) var lensSamples: [LensLayer.Kind: CGImage] = [:]
    private(set) var isChanged = false
    /// The new photo, once an edit is saved as a copy.
    private(set) var copy: String?
    /// The camera and its settings, for the frame.
    private(set) var caption: Frame.Caption?
    var problem: String?
    var edit = PhotoEdit() {
        didSet {
            guard edit != oldValue else { return }
            remember(oldValue)
            draw()
        }
    }

    private struct Step { let place: Int; let edit: PhotoEdit }

    /// Earlier edits, to step back to, and the ones stepped back from.
    private var past: [Step] = []
    private var future: [Step] = []
    /// Where the change that is still going on started. All of a slider's movement is one step.
    private var stepStart: PhotoEdit?
    private var stepEnd: Task<Void, Never>?
    private var isStepping = false

    var canUndo: Bool { !past.isEmpty || stepStart != nil }
    var canRedo: Bool { !future.isEmpty }

    private func remember(_ old: PhotoEdit) {
        guard phase == .ready, !isStepping else { return }
        future = []
        if stepStart == nil { stepStart = old }
        stepEnd?.cancel()
        stepEnd = Task {
            try? await Task.sleep(for: .seconds(0.6))
            if !Task.isCancelled { finishStep() }
        }
    }

    private func finishStep() {
        stepEnd?.cancel()
        if let stepStart, stepStart != edit { past.append(Step(place: drawnFor, edit: stepStart)) }
        stepStart = nil
    }

    func undo() {
        finishStep()
        step(from: &past, to: &future)
    }

    func redo() {
        step(from: &future, to: &past)
    }

    private func step(from steps: inout [Step], to others: inout [Step]) {
        while let step = steps.popLast() {
            // How another photo was cropped stays with that photo.
            let new = step.place == drawnFor ? step.edit : step.edit.pasted(onto: edit, caption: caption)
            guard new != edit else { continue }
            others.append(Step(place: drawnFor, edit: edit))
            replace(with: new)
            return
        }
    }

    /// Without counting as a step of its own.
    private func replace(with other: PhotoEdit) {
        isStepping = true
        paused = [:]
        edit = other
        isStepping = false
    }

    // MARK: - Many photos

    /// All of them get the edit, except for the crop, which each has for itself.
    let assets: [PHAsset]
    /// The one on screen.
    private(set) var place = 0
    /// While the next photo opens.
    private(set) var isSwitching = false
    var isMany: Bool { assets.count > 1 }

    private struct Loaded {
        let source: PhotoSource
        let small: CIImage
        let before: CGImage?
        let caption: Frame.Caption?
    }

    private struct Unopened: Error { let text: String }

    /// The last few, since each takes some 15 MB.
    private var loaded: [(place: Int, photo: Loaded)] = []
    private var crops: [Int: Crop] = [:]
    private var cropsBefore: [Int: Crop] = [:]
    private var switching: Task<Void, Never>?

    /// What to change once the editor closes.
    struct Many {
        let edit: PhotoEdit
        /// False when only crops changed. Then every photo keeps the rest of its own edit.
        let isForAll: Bool
        /// Auto gives every photo its own light and color.
        var isAuto = false
        let crops: [String: Crop]
    }

    var many: Many {
        var all = crops
        if !isSwitching { all[place] = edit.crop }
        let changed = all.filter { $0.value != cropsBefore[$0.key] }
        let common = shared(edit)
        return Many(
            edit: edit, isForAll: common != PhotoEdit() || common != shared(opened), isAuto: isAuto,
            crops: Dictionary(uniqueKeysWithValues: changed.map { (assets[$0.key].localIdentifier, $0.value) })
        )
    }

    /// Without what belongs to one photo.
    private func shared(_ edit: PhotoEdit) -> PhotoEdit { edit.pasted(onto: PhotoEdit(), caption: Frame.Caption(title: "", line: "")) }

    func show(_ next: Int) {
        guard phase == .ready, assets.indices.contains(next), next != place else { return }
        finishStep()
        if !isSwitching { crops[place] = edit.crop }
        place = next
        isSwitching = true
        switching?.cancel()
        switching = Task {
            let result = await load(next)
            guard !Task.isCancelled else { return }
            defer { if !Task.isCancelled { isSwitching = false } }
            switch result {
            case .success(let photo):
                let color = isAuto ? await balanced(edit.color, photo.small) : nil
                guard !Task.isCancelled else { return }
                use(photo, color)
            case .failure(let failure):
                problem = failure.text
                // Its crop must not end up on the photo that couldn't be opened.
                place = drawnFor
            }
        }
    }

    private func use(_ photo: Loaded, _ balanced: ColorEdit?) {
        // With the photo it was made on.
        finishStep()
        (source, small, before, caption) = (photo.source, photo.small, photo.before, photo.caption)
        let own = photo.source.edit?.crop ?? Crop()
        if cropsBefore[place] == nil { cropsBefore[place] = own }
        var other = PhotoEdit()
        other.crop = crops[place] ?? own
        drawnFor = place
        isStepping = true
        var next = edit.pasted(onto: other, caption: caption)
        if let balanced {
            next.color = balanced
            auto?.after = balanced
        }
        edit = next
        isStepping = false
        draw()
    }

    private func load(_ place: Int) async -> Result<Loaded, Unopened> {
        if let known = loaded.first(where: { $0.place == place }) { return .success(known.photo) }
        let asset = assets[place]
        guard let source = await PhotoSource.open(asset) else {
            return .failure(Unopened(text: String(localized: "Photos couldn't open this photo.")))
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
            return .failure(Unopened(text: String(localized: "This iPhone can't open this photo's file.")))
        }
        let before = await Self.render(PhotoEdit(), small, Grade(PhotoEdit(), look: nil), context)
        // Only many photos wait for it, since it reads the file a second time.
        let caption = isMany ? await PhotoLibrary.caption(of: asset.localIdentifier) : nil
        let photo = Loaded(source: source, small: small, before: before, caption: caption)
        if isMany { loaded = loaded.suffix(3) + [(place, photo)] }
        return .success(photo)
    }

    // MARK: - Auto

    private var auto: (before: ColorEdit, after: ColorEdit)?
    var isAuto: Bool { auto?.after == edit.color }

    private func balanced(_ color: ColorEdit, _ photo: CIImage) async -> ColorEdit {
        let context = self.context
        return await Task.detached(priority: .userInitiated) { color.balanced(for: photo, with: context) }.value
    }

    /// Balances light and color, or takes that back.
    func toggleAuto() {
        if let auto, isAuto {
            paused = [:]
            edit.color = auto.before
            return
        }
        guard let small else { return }
        Task {
            let (before, now) = (edit.color, place)
            let after = await balanced(before, small)
            guard now == place, edit.color == before else { return }
            paused = [:]
            auto = (before, after)
            edit.color = after
        }
    }

    func paste(_ copied: PhotoEdit) {
        var pasted = copied.pasted(onto: edit, caption: caption)
        if let look = pasted.look, looks.cube(look) == nil {
            pasted.look = nil
            problem = String(localized: "The copied look was deleted, so this is the rest of the edit.")
        }
        paused = [:]
        edit = pasted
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

    /// Looks used since the editor opened, the newest first. They stay in the row, so they can be compared.
    private(set) var tried: [String] = []

    func pick(_ look: String?) {
        // The one before can come from a saved or pasted edit.
        for id in [edit.look, look].compactMap({ $0 }) where !tried.contains(id) { tried.insert(id, at: 0) }
        if let strength = paused.removeValue(forKey: \.strength) { edit.strength = strength }
        edit.look = look
    }

    func clear() {
        paused = [:]
        edit = PhotoEdit()
    }

    var isCropping = false {
        didSet { if isCropping != oldValue { draw() } }
    }

    /// While moving the light, which can only be placed on the photo itself.
    var isPlacingLight = false {
        didSet { if isPlacingLight != oldValue { draw() } }
    }

    private struct Shown: Equatable {
        var edit: PhotoEdit
        let isWhole: Bool
        let place: Int
    }

    /// While cropping, moving the photo needs no new drawing, only turning, flipping and tilting it do.
    private var shown: Shown {
        var shown = Shown(edit: edit, isWhole: isCropping, place: drawnFor)
        if isCropping {
            (shown.edit.crop.aspect, shown.edit.crop.angle, shown.edit.crop.zoom) = (nil, 0, 1)
            (shown.edit.crop.x, shown.edit.crop.y) = (0, 0)
            // These go around what is kept.
            shown.edit.frame = Frame()
            shown.edit.vignette = 0
            shown.edit.effects.leak = 0
            shown.edit.lens.layers.removeAll { !$0.kind.isLight }
        } else if isPlacingLight {
            shown.edit.frame = Frame()
        }
        return shown
    }

    private var opened = PhotoEdit()
    private var source: PhotoSource?
    private var small: CIImage?
    /// The photo that `small` belongs to.
    private var drawnFor = 0
    private var drawing: Task<Void, Never>?
    private var grade: (color: ColorEdit, look: String?, strength: Double, value: Grade)?
    private let context = CIContext()

    init(assets: [PHAsset], looks: LookStore, log: EditLog) {
        self.assets = assets
        self.looks = looks
        self.log = log
    }

    /// The photo's size after its quarter turns, for the places of lights.
    var turnedSize: CGSize {
        let size = small?.extent.size ?? CGSize(width: 3, height: 2)
        return edit.crop.turns % 2 == 0 ? size : CGSize(width: size.height, height: size.width)
    }

    var hasChanges: Bool {
        guard isMany else { return edit != opened }
        let changes = many
        return changes.isForAll || !changes.crops.isEmpty
    }

    func open() async {
        guard source == nil else { return }
        let photo: Loaded
        switch await load(0) {
        case .success(let first): photo = first
        case .failure(let failure):
            phase = .failed(failure.text)
            return
        }
        let source = photo.source
        (self.source, small, before, caption) = (source, photo.small, photo.before, photo.caption)
        isChanged = source.isChanged
        opened = source.edit ?? PhotoEdit()
        if let look = opened.look, looks.cube(look) == nil {
            problem = String(localized: "The look used last time was deleted, so it's not shown.")
            opened.look = nil
        }
        cropsBefore[0] = opened.crop
        edit = opened
        phase = .ready
        draw()
        if !isMany { caption = await PhotoLibrary.caption(of: assets[0].localIdentifier) }
        await loadSamples()
    }

    func loadSamples() async {
        guard let small else { return }
        let tiny = small.fitted(to: 200)
        for look in looks.looks where samples[look.id] == nil {
            guard let cube = looks.cube(look.id) else { continue }
            samples[look.id] = await Self.render(PhotoEdit(), tiny, Grade(PhotoEdit(), look: cube), context)
        }
    }

    func loadLensSamples(first: [LensLayer.Kind] = []) async {
        guard let small else { return }
        let tiny = small.fitted(to: 300)
        let plain = Grade(PhotoEdit(), look: nil)
        for kind in first + LensLayer.Kind.allCases where lensSamples[kind] == nil {
            guard !Task.isCancelled else { return }
            var edit = PhotoEdit()
            var layer = LensLayer(kind)
            layer.strength = 1
            edit.lens.layers = [layer]
            lensSamples[kind] = await Self.render(edit, tiny, plain, context)
        }
    }

    /// Draws the newest change, and skips the ones it can't keep up with.
    private func draw() {
        guard drawing == nil, small != nil else { return }
        drawing = Task {
            var drawn: Shown?
            while drawn != shown, let small {
                let now = shown
                let grade = await currentGrade()
                if now.isWhole {
                    if let image = await Self.renderWhole(now.edit, small, grade, context) { whole = image }
                } else if let image = await Self.render(now.edit, small, grade, context) {
                    picture = image
                    whole = nil
                }
                drawn = now
            }
            drawing = nil
        }
    }

    private func currentGrade() async -> Grade {
        let edit = self.edit
        if let grade, grade.color == edit.color, grade.look == edit.look, grade.strength == edit.strength { return grade.value }
        let base = edit.look.flatMap(looks.cube)
        let value = await Task.detached(priority: .userInitiated) { Grade(edit, look: base) }.value
        grade = (edit.color, edit.look, edit.strength, value)
        return value
    }

    /// The colors and the look of this edit as one table, to save as a new look.
    func combinedCube() async -> Cube {
        let edit = self.edit
        let base = edit.look.flatMap(looks.cube)
        return await Task.detached(priority: .userInitiated) { Cube(edit.color, look: base, strength: edit.strength) }.value
    }

    nonisolated private static func render(
        _ edit: PhotoEdit, _ image: CIImage, _ grade: Grade, _ context: CIContext
    ) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            let result = edit.apply(to: image, grade: grade)
            return context.createCGImage(result, from: result.extent)
        }.value
    }

    nonisolated private static func renderWhole(
        _ edit: PhotoEdit, _ image: CIImage, _ grade: Grade, _ context: CIContext
    ) async -> Whole? {
        await Task.detached(priority: .userInitiated) { () -> Whole? in
            let result = edit.apply(to: image, grade: grade)
            guard let sharp = context.createCGImage(result, from: result.extent) else { return nil }
            // Small, since a blur hides that, and it moves with every touch.
            let tiny = CIImage(cgImage: sharp).fitted(to: 400)
            let soft = tiny.clampedToExtent().applyingGaussianBlur(sigma: 6).cropped(to: tiny.extent)
            guard let blurred = context.createCGImage(soft, from: tiny.extent) else { return nil }
            return Whole(sharp: sharp, blurred: blurred)
        }.value
    }

    /// Returns whether it worked.
    func save(asCopy: Bool) async -> Bool {
        guard let source else { return false }
        let (edit, grade, context) = (self.edit, await currentGrade(), self.context)
        return await run {
            if asCopy {
                let copy = try await source.saveCopy(edit, grade: grade, with: context)
                await self.log.add(copy, edit)
                await MainActor.run { self.copy = copy }
            } else if edit == PhotoEdit(), source.isChanged {
                try await source.revert()
            } else {
                try await source.save(edit, grade: grade, with: context)
                await self.log.add(source.asset.localIdentifier, edit)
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
            // At a lower priority, Photos opens a second connection to its database first, which can take a minute.
            try await Task.detached(priority: .userInitiated, operation: work).value
            return true
        } catch {
            // Photos asks before changing a photo, and saying no isn't a problem.
            if (error as? PHPhotosError)?.code != .userCancelled { problem = error.localizedDescription }
            return false
        }
    }
}
