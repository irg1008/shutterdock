import CoreGraphics
import Foundation

/// Lights lie on the whole photo, after its quarter turns, so they are cropped with it. Fingers and new lights work in the
/// part that is kept. Places go from 0 to 1, right and up, and sizes are the photo's after its quarter turns.
extension Crop {
    /// Where a place on the photo shows in the part that is kept.
    public func shown(_ place: CGPoint, in whole: CGSize) -> CGPoint {
        let kept = placement(in: whole)
        let (tilt, scale) = tilting
        let point = SIMD2<Double>(Double(2 * place.x - 1), Double(2 * place.y - 1))
        // Far outside, a tilted photo would come around from the other side.
        let tilted = point * scale / max(0.2, 1 - tilt.x * point.x - tilt.y * point.y)
        let away = CGPoint(x: tilted.x * whole.width / 2 - kept.center.x, y: tilted.y * whole.height / 2 - kept.center.y)
        let turned = away.applying(CGAffineTransform(rotationAngle: -angle * .pi / 180))
        return CGPoint(x: turned.x / kept.size.width + 0.5, y: turned.y / kept.size.height + 0.5)
    }

    /// The other way round.
    public func onPhoto(_ place: CGPoint, in whole: CGSize) -> CGPoint {
        let kept = placement(in: whole)
        let (tilt, scale) = tilting
        let away = CGPoint(x: (place.x - 0.5) * kept.size.width, y: (place.y - 0.5) * kept.size.height)
            .applying(CGAffineTransform(rotationAngle: angle * .pi / 180))
        let tilted = SIMD2<Double>(
            Double((away.x + kept.center.x) / (whole.width / 2)), Double((away.y + kept.center.y) / (whole.height / 2))
        )
        let point = tilted / max(0.2, scale + tilt.x * tilted.x + tilt.y * tilted.y)
        return CGPoint(x: (point.x + 1) / 2, y: (point.y + 1) / 2)
    }

    /// A light made for the part that is kept, as it has to lie on the photo to look the same there.
    public func placed(_ layer: LensLayer, in whole: CGSize) -> LensLayer {
        guard layer.kind.isLight else { return layer }
        var layer = layer
        if !layer.kind.drifts {
            let place = onPhoto(CGPoint(x: layer.x, y: layer.y), in: whole)
            (layer.x, layer.y) = (Double(place.x), Double(place.y))
        }
        let kept = placement(in: whole).size
        layer.grow(by: max(kept.width, kept.height) / max(whole.width, whole.height))
        layer.turn(by: angle)
        return layer
    }

    /// Where a layer is on the part that is kept.
    public func place(of layer: LensLayer, in whole: CGSize) -> CGPoint {
        layer.isInTheMiddle ? CGPoint(x: 0.5, y: 0.5) : shown(CGPoint(x: layer.x, y: layer.y), in: whole)
    }

    /// Moves a layer by shares of the part that is kept, so that it stays under the finger.
    public func move(_ layer: inout LensLayer, _ right: Double, _ up: Double, in whole: CGSize) {
        let start = layer.kind.drifts ? CGPoint(x: 0.5, y: 0.5) : place(of: layer, in: whole)
        let (old, new) = (onPhoto(start, in: whole), onPhoto(CGPoint(x: start.x + right, y: start.y + up), in: whole))
        if layer.isInTheMiddle { (layer.x, layer.y, layer.isMoved) = (Double(old.x), Double(old.y), true) }
        layer.move(new.x - old.x, new.y - old.y)
    }

    /// Takes a light along when the photo is turned or flipped from another crop to this one.
    func follow(_ layer: inout LensLayer, from old: Crop) {
        guard layer.kind.hasPlace || layer.kind.isLight else { return }
        let place = oriented(old.unoriented(SIMD2(layer.x - 0.5, layer.y - 0.5)))
        (layer.x, layer.y) = (place.x + 0.5, place.y + 0.5)
        // Rain still falls down.
        guard layer.kind != .rain else { return }
        let straight = (old.isFlipped ? -1.0 : 1) * (layer.turn + 90 * Double(old.turns))
        layer.turn(by: (isFlipped ? -straight : straight) - 90 * Double(turns) - layer.turn)
    }

    /// Flipped first and then turned, as in `apply`.
    private func oriented(_ place: SIMD2<Double>) -> SIMD2<Double> {
        var place = isFlipped ? SIMD2(-place.x, place.y) : place
        for _ in 0..<(turns % 4) { place = SIMD2(place.y, -place.x) }
        return place
    }

    private func unoriented(_ place: SIMD2<Double>) -> SIMD2<Double> {
        var place = place
        for _ in 0..<(turns % 4) { place = SIMD2(-place.y, place.x) }
        return isFlipped ? SIMD2(-place.x, place.y) : place
    }
}

extension PhotoEdit {
    /// Earlier versions placed lights on the part that is kept. The photo's size is the one of its file.
    public mutating func anchorLights(in photo: CGSize) {
        guard lens.isOnFrame else { return }
        lens.isOnFrame = false
        guard crop != Crop() else { return }
        let whole = crop.turns % 2 == 0 ? photo : CGSize(width: photo.height, height: photo.width)
        lens.layers = lens.layers.map { crop.placed($0, in: whole) }
    }

    /// Whether `anchorLights` still has to run.
    public var needsAnchor: Bool { lens.isOnFrame }
}
