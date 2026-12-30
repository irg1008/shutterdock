import Foundation

/// The edits of photos that are open together. Each has its own, and a change can go to all of them or to one.
///
/// Photos open one by one, so changes for all are also kept in order, for the ones that open later or never.
public struct ManyEdits: Equatable, Sendable {
    public struct Photo: Equatable, Sendable {
        /// As it was saved.
        public let own: PhotoEdit
        /// What Auto would do to it.
        let balance: ColorEdit
        /// Its camera and settings.
        public fileprivate(set) var caption: Frame.Caption?
        public fileprivate(set) var edit: PhotoEdit
        private var auto: Auto?

        private struct Auto: Equatable { let before: ColorEdit; var amount: Double }

        init(own: PhotoEdit, balance: ColorEdit, caption: Frame.Caption?) {
            (self.own, self.balance, self.caption, edit) = (own, balance, caption, own)
        }

        /// How much of Auto is on, where 1 is all of it. Nil without Auto, or once its values were changed by hand.
        public var autoAmount: Double? {
            guard let auto, mixed(auto) == edit.color else { return nil }
            return auto.amount
        }

        /// Curves aren't part of Auto.
        private func mixed(_ auto: Auto) -> ColorEdit {
            var color = auto.before.mixed(with: balance, auto.amount)
            color.curves = edit.color.curves
            return color
        }

        fileprivate mutating func setAuto(_ amount: Double?) {
            let isOn = autoAmount != nil
            if let amount {
                if isOn { auto?.amount = amount } else { auto = Auto(before: edit.color, amount: amount) }
                edit.color = mixed(auto!)
            } else if isOn {
                auto?.amount = 0
                edit.color = mixed(auto!)
                auto = nil
            }
        }

        fileprivate mutating func take(_ parts: [Int], from other: PhotoEdit) {
            for part in parts { Part.all[part].copy(other, &edit) }
            if edit.frame.caption != nil { edit.frame.caption = caption }
        }
    }

    private enum Change: Equatable { case set(PhotoEdit, [Int]), auto(Double?) }

    /// The ones that were open, by their place.
    public private(set) var photos: [Int: Photo] = [:]
    private var changes: [Change] = []

    public init() {}

    /// Another photo's edit for all of them. How a photo is cropped stays with that photo.
    public init(pasting edit: PhotoEdit) { changes = [.set(edit, Array(Part.all.indices))] }

    public var changesAll: Bool { !changes.isEmpty }

    /// Whether any of so many photos would end up different.
    public func hasChanges(of count: Int) -> Bool {
        photos.values.contains { $0.edit != $0.own } || changesAll && photos.count < count
    }

    public var usesAuto: Bool { changes.contains { if case .auto = $0 { true } else { false } } }
    public var usesCaption: Bool { changes.contains { if case .set(let edit, _) = $0 { edit.frame.caption != nil } else { false } } }

    /// Does what was changed for all to a photo that opens now.
    public mutating func open(_ place: Int, own: PhotoEdit, balance: ColorEdit, caption: Frame.Caption?) {
        guard photos[place] == nil else { return }
        photos[place] = changed(own: own, balance: balance, caption: caption)
    }

    /// A photo with everything that was changed for all.
    public func changed(own: PhotoEdit, balance: ColorEdit, caption: Frame.Caption?) -> Photo {
        var photo = Photo(own: own, balance: balance, caption: caption)
        for change in changes {
            switch change {
            case .set(let edit, let parts): photo.take(parts, from: edit)
            case .auto(let amount): photo.setAuto(amount)
            }
        }
        return photo
    }

    /// Photos that opened since these edits were kept.
    public mutating func adopt(_ later: ManyEdits) {
        for (place, photo) in later.photos { open(place, own: photo.own, balance: photo.balance, caption: photo.caption) }
    }

    /// Only what is different goes to the others, so that they keep the rest of their own edits.
    public mutating func change(_ place: Int, to edit: PhotoEdit, all: Bool) {
        guard let old = photos[place]?.edit else { return }
        photos[place]?.edit = edit
        guard all else { return }
        // Turning a photo moves its lights along, which belongs to that photo.
        let isCrop = old.crop != edit.crop
        send(edit, Part.all.indices.filter { !(isCrop && Part.all[$0].isLens) && !Part.all[$0].isSame(old, edit) }, from: place)
    }

    /// A change to one photo, whatever goes to the others.
    public mutating func changeOne(_ place: Int, _ work: (inout PhotoEdit) -> Void) {
        guard var edit = photos[place]?.edit else { return }
        work(&edit)
        photos[place]?.edit = edit
    }

    public mutating func setCaption(_ caption: Frame.Caption?, at place: Int) { photos[place]?.caption = caption }

    /// Everything but the crop, also what is the same already on this photo.
    public mutating func replace(_ place: Int, with edit: PhotoEdit, all: Bool) {
        photos[place]?.take(Array(Part.all.indices), from: edit)
        if all { send(edit, Array(Part.all.indices), from: place) }
    }

    /// Nil turns it off. Every photo gets its own balance.
    public mutating func setAuto(_ amount: Double?, at place: Int, all: Bool) {
        guard all else { return photos[place]?.setAuto(amount) ?? () }
        for other in photos.keys { photos[other]?.setAuto(amount) }
        if case .auto = changes.last, amount != nil { changes.removeLast() }
        changes.append(.auto(amount))
    }

    private mutating func send(_ edit: PhotoEdit, _ parts: [Int], from place: Int) {
        guard !parts.isEmpty else { return }
        for other in photos.keys where other != place { photos[other]?.take(parts, from: edit) }
        if case .set(var before, let known) = changes.last {
            for part in parts { Part.all[part].copy(edit, &before) }
            changes[changes.count - 1] = .set(before, Array(Set(known).union(parts)).sorted())
        } else {
            changes.append(.set(edit, parts))
        }
    }
}

/// One thing that can go from one edit to another without the rest.
private struct Part: Sendable {
    var isLens = false
    let isSame: @Sendable (PhotoEdit, PhotoEdit) -> Bool
    let copy: @Sendable (PhotoEdit, inout PhotoEdit) -> Void

    init<Value: Equatable & Sendable>(_ path: WritableKeyPath<PhotoEdit, Value> & Sendable) {
        isSame = { $0[keyPath: path] == $1[keyPath: path] }
        copy = { $1[keyPath: path] = $0[keyPath: path] }
    }

    private init(isLens: Bool = false, isSame: @escaping @Sendable (PhotoEdit, PhotoEdit) -> Bool, copy: @escaping @Sendable (PhotoEdit, inout PhotoEdit) -> Void) {
        (self.isLens, self.isSame, self.copy) = (isLens, isSame, copy)
    }

    /// A look comes with its strength, while a strength alone leaves each photo its look.
    private static let look = Part(isSame: { $0.look == $1.look }, copy: { ($1.look, $1.strength) = ($0.look, $0.strength) })

    /// Lights go where they were on the first photo, however this one was turned.
    private static let lens = Part(isLens: true, isSame: { $0.lens == $1.lens }, copy: {
        $1.lens = $0.lens
        $1.lens.isOnFrame = false
    })

    static let all: [Part] = [
        Part(\.color.exposure), Part(\.color.contrast), Part(\.color.highlights), Part(\.color.shadows), Part(\.color.whites),
        Part(\.color.blacks), Part(\.color.warmth), Part(\.color.tint), Part(\.color.saturation), Part(\.color.vibrance),
        Part(\.color.curves.all), Part(\.color.curves.red), Part(\.color.curves.green), Part(\.color.curves.blue),
        look, Part(\.strength), Part(\.sharpness), Part(\.clarity), Part(\.vignette), Part(\.frame), lens,
        Part(\.effects.haze), Part(\.effects.glow), Part(\.effects.halation), Part(\.effects.leak), Part(\.effects.grain),
    ]
}

extension ColorEdit {
    /// 0 is all of this one, 1 all of the other, and more goes past it.
    func mixed(with other: ColorEdit, _ amount: Double) -> ColorEdit {
        var color = self
        let paths: [WritableKeyPath<ColorEdit, Double>] = [
            \.exposure, \.contrast, \.highlights, \.shadows, \.whites, \.blacks, \.warmth, \.tint, \.saturation, \.vibrance,
        ]
        for path in paths { color[keyPath: path] = min(1, max(-1, self[keyPath: path] * (1 - amount) + other[keyPath: path] * amount)) }
        return color
    }
}
