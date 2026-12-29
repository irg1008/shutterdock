import CoreGraphics
import Foundation
import Synchronization

/// Draws the light of a layer on black, a bit smaller than the photo. Light is soft, so that doesn't show.
struct LensDrawing {
    private typealias Color = (red: Double, green: Double, blue: Double)

    private static let side = 1000.0
    private static let warm: Color = (1, 0.86, 0.66)
    private static let cold: Color = (0.45, 0.7, 1)
    private static let white: Color = (1, 1, 1)

    private let context: CGContext
    private let frame: CGRect
    private let light: CGPoint
    private let scale: Double
    private let turn: Double
    private var random: Dice

    // MARK: Kept pictures

    /// Only what changes the drawing. Strength, color and softness come later, so changing those is instant.
    private struct Key: Equatable {
        let kind: LensLayer.Kind
        let values: [Double]
    }

    /// The newest last. Each takes about 5 MB.
    private static let kept = Mutex<[(key: Key, picture: CGImage)]>([])

    static func picture(of layer: LensLayer, shape: CGSize) -> CGImage? {
        let factor = side / max(shape.width, shape.height, 1)
        let (width, height) = (max(1, (shape.width * factor).rounded()), max(1, (shape.height * factor).rounded()))
        let key = Key(kind: layer.kind, values: [layer.size, layer.turn, layer.x, layer.y, Double(layer.seed), width, height])
        // A picture in use moves to the end, so moving one light doesn't push out the pictures of the other layers.
        let known = kept.withLock { kept -> CGImage? in
            guard let index = kept.firstIndex(where: { $0.key == key }) else { return nil }
            let found = kept.remove(at: index)
            kept.append(found)
            return found.picture
        }
        if let known { return known }
        guard let context = canvas(Int(width), Int(height)) else { return nil }
        var drawing = LensDrawing(context, CGRect(x: 0, y: 0, width: width, height: height), layer)
        drawing.draw(layer.kind)
        guard let picture = context.makeImage() else { return nil }
        kept.withLock { kept in
            kept.append((key, picture))
            if kept.count > 12 { kept.removeFirst() }
        }
        return picture
    }

    /// Fine steps, or a wide glow would show bands.
    private static func canvas(_ width: Int, _ height: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let fine = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 16, bytesPerRow: 0, space: space, bitmapInfo: fine)
            ?? CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
    }

    /// Takes the hard edges off beams and bands.
    static func blur(of kind: LensLayer.Kind) -> Double {
        switch kind {
        case .beams: 5
        case .shafts: 9
        case .prism: 6
        case .fog: 8
        case .lines, .rain: 0.8
        default: 0
        }
    }

    private init(_ context: CGContext, _ frame: CGRect, _ layer: LensLayer) {
        self.context = context
        self.frame = frame
        light = CGPoint(x: frame.width * layer.x, y: frame.height * layer.y)
        scale = layer.scale
        turn = layer.turn * .pi / 180
        random = Dice(state: UInt64(truncatingIfNeeded: layer.seed) &* 0x9E37_79B9_7F4A_7C15 &+ 7)
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        context.fill(frame)
        context.setBlendMode(.screen)
    }

    // MARK: Effects

    private mutating func draw(_ kind: LensLayer.Kind) {
        switch kind {
        case .beams: beams()
        case .shafts: shafts()
        case .sunstar: sunstar()
        case .flare: flare()
        case .cinema: cinema()
        case .halo: halo()
        case .glow: sun(1)
        case .ghosts: ghosts()
        case .prism: prism()
        case .lines: lines()
        case .fog: fog()
        case .bokeh: bokeh()
        case .snow: specks(260, 0.0022...0.011, 0.45...1, Self.white)
        case .dust: specks(190, 0.0014...0.0065, 0.35...0.95, Self.warm)
        case .rain: rain()
        // These come from the photo itself.
        case .rays, .streaks, .cross, .swirl, .softEdges, .fringe: break
        }
    }

    /// The glow around the light, brighter toward its middle.
    private func sun(_ strength: Double) {
        glow(light, 0.55 * scale, (1, 0.62, 0.34), 0.45 * strength)
        glow(light, 0.26 * scale, (1, 0.8, 0.55), 0.6 * strength)
        glow(light, 0.08 * scale, (1, 0.97, 0.9), strength)
    }

    private mutating func beams() {
        glow(light, 0.4 * scale, Self.warm, 0.45)
        for beam in 0..<16 {
            let angle = turn + (Double(beam) + random.next(-0.4...0.4)) / 16 * 2 * .pi
            let width = random.next(0.012...0.06)
            let reach = Self.side * 1.1 * scale * random.next(0.6...1)
            context.saveGState()
            context.move(to: light)
            for side in [-width, width] {
                context.addLine(to: CGPoint(x: light.x + 2 * reach * cos(angle + side), y: light.y + 2 * reach * sin(angle + side)))
            }
            context.closePath()
            context.clip()
            glow(light, reach / Self.side, Self.warm, random.next(0.25...0.75))
            context.restoreGState()
        }
    }

    private mutating func shafts() {
        context.translateBy(x: light.x, y: light.y)
        context.rotate(by: turn - 0.3 * .pi)
        let length = Self.side * 1.3
        for band in -3...3 {
            let middle = (Double(band) + random.next(-0.25...0.25)) * 0.1 * Self.side * scale
            let width = random.next(0.02...0.075) * Self.side * scale
            let alpha = random.next(0.3...0.7)
            context.saveGState()
            context.clip(to: CGRect(x: -length, y: middle - width / 2, width: 2 * length, height: width))
            if let fade = gradient([(0, Self.warm, alpha), (0.35, Self.warm, 0.6 * alpha), (1, Self.warm, 0)]) {
                context.drawLinearGradient(fade, start: CGPoint(x: -0.15 * length, y: 0), end: CGPoint(x: length, y: 0), options: .drawsBeforeStartLocation)
            }
            context.restoreGState()
        }
    }

    private func sunstar() {
        sun(0.75)
        for spike in 0..<14 {
            let isLong = spike.isMultiple(of: 2)
            let angle = turn + Double(spike) / 14 * 2 * .pi
            let length = (isLong ? 0.3 : 0.17) * scale
            // Each starts in the light, so its middle lies half its length away.
            let place = CGPoint(x: light.x + cos(angle) * length * 0.35 * Self.side, y: light.y + sin(angle) * length * 0.35 * Self.side)
            line(place, angle, length * 0.65, 0.0042 * scale, (1, 0.95, 0.85), isLong ? 1 : 0.8)
        }
        glow(light, 0.05 * scale, Self.white, 1)
    }

    private func flare() {
        sun(0.9)
        // Spots on the line from the light through the middle of the photo.
        let spots: [(along: Double, size: Double, edge: Double, color: Color, alpha: Double)] = [
            (0.45, 0.018, 0.3, (0.6, 1, 0.4), 0.4), (0.8, 0.04, 0.15, (0.5, 0.9, 1), 0.33), (1.25, 0.025, 0.3, (1, 0.6, 0.3), 0.4),
            (1.6, 0.075, 0.12, (0.5, 0.85, 1), 0.27), (1.95, 0.03, 0.2, (0.75, 0.45, 1), 0.35), (2.3, 0.12, 0.1, (1, 0.7, 0.4), 0.22),
        ]
        for spot in spots { self.spot(across(spot.along), spot.size * scale, spot.color, spot.alpha, edge: spot.edge) }
    }

    /// As from the wide lenses used for films: a long blue line, and tall spots.
    private func cinema() {
        line(light, turn, 0.95 * scale, 0.05 * scale, Self.cold, 0.35)
        line(light, turn, 0.85 * scale, 0.012 * scale, (0.35, 0.62, 1), 0.95)
        line(light, turn, 0.4 * scale, 0.004 * scale, (0.85, 0.94, 1), 1)
        glow(light, 0.16 * scale, Self.cold, 0.6)
        glow(light, 0.045 * scale, Self.white, 1)
        for (along, size, alpha) in [(0.6, 0.03, 0.3), (1.35, 0.045, 0.24), (1.9, 0.02, 0.4), (2.3, 0.075, 0.18)] {
            let place = across(along)
            stretched(place, turn + .pi / 2, 0.55) { spot(place, size * 1.6 * scale, Self.cold, alpha, edge: 0.2) }
        }
    }

    private func halo() {
        glow(light, 0.12 * scale, Self.warm, 0.85)
        rainbow(light, 0.33 * scale, 0.05 * scale, 0.75)
        rainbow(light, 0.5 * scale, 0.05 * scale, 0.22)
    }

    private mutating func ghosts() {
        for _ in 0..<11 {
            let along = random.next(0.25...2.4)
            let size = random.next(0.012...0.09) * scale
            spot(across(along), size, Self.hue(random.next(0...1), 0.55), random.next(0.12...0.45), edge: random.next(0.06...0.4))
        }
    }

    /// A piece of a rainbow that goes through the light.
    private func prism() {
        let radius = 0.6 * scale
        let away = turn + 0.25 * .pi
        let middle = CGPoint(x: light.x - cos(away) * radius * 0.94 * Self.side, y: light.y - sin(away) * radius * 0.94 * Self.side)
        for (reach, alpha) in [(0.46, 0.09), (0.4, 0.1), (0.34, 0.11), (0.28, 0.11), (0.22, 0.12), (0.16, 0.12), (0.1, 0.12)] {
            context.saveGState()
            context.move(to: middle)
            context.addArc(center: middle, radius: radius * 1.5 * Self.side, startAngle: away - reach, endAngle: away + reach, clockwise: false)
            context.closePath()
            context.clip()
            rainbow(middle, radius, 0.12 * scale, alpha)
            context.restoreGState()
        }
    }

    private mutating func lines() {
        for _ in 0..<9 {
            let aside = random.next(-0.16...0.16) * Self.side * scale
            let along = random.next(-0.15...0.15) * Self.side
            let place = CGPoint(x: light.x + cos(turn) * along - sin(turn) * aside, y: light.y + sin(turn) * along + cos(turn) * aside)
            let color: Color = (random.next(0.4...0.9), random.next(0.65...0.95), 1)
            line(place, turn, random.next(0.25...0.8), random.next(0.002...0.007) * scale, color, random.next(0.3...0.95))
        }
    }

    private mutating func fog() {
        for _ in 0..<110 {
            // Thickest at its height, and thinner away from it.
            let height = light.y + (random.next(-1...1) + random.next(-1...1)) * 0.17 * Self.side * scale
            let place = CGPoint(x: anywhere(0.2, light.x / frame.width) * frame.width, y: height)
            let width = random.next(0.12...0.42) * scale
            line(place, random.next(-0.12...0.12), width, width * random.next(0.22...0.5), (0.93, 0.96, 1), random.next(0.09...0.26))
        }
    }

    private mutating func bokeh() {
        for _ in 0..<26 {
            let place = anywhere()
            let size = random.next(0.016...0.055) * scale
            let color = random.next(0...1) < 0.7 ? Self.hue(random.next(0.04...0.13), 0.6) : Self.hue(random.next(0.5...0.95), 0.45)
            let alpha = random.next(0.12...0.55)
            // Brighter at the rim, as from a real lens.
            radial(place, size, [(0, color, alpha * 0.62), (0.8, color, alpha * 0.75), (0.93, color, alpha), (1, color, 0)])
        }
    }

    private mutating func specks(_ count: Int, _ sizes: ClosedRange<Double>, _ alphas: ClosedRange<Double>, _ color: Color) {
        for _ in 0..<count {
            let place = anywhere()
            // Many small ones, and a few large and faint ones close to the lens.
            let near = pow(random.next(0...1), 4)
            let size = (sizes.lowerBound + (sizes.upperBound - sizes.lowerBound) * near) * scale
            let alpha = random.next(alphas) * (1 - 0.6 * near)
            spot(place, size, color, alpha, edge: 0.75)
            if near > 0.6 { spot(place, size * 2.2, color, alpha * 0.4, edge: 0.6) }
        }
    }

    private mutating func rain() {
        for _ in 0..<230 {
            let place = anywhere()
            let near = pow(random.next(0...1), 2.5)
            line(
                place, 0.46 * .pi + turn + random.next(-0.03...0.03), (0.03 + 0.09 * near) * scale, (0.0016 + 0.0026 * near) * scale,
                (0.85, 0.92, 1), random.next(0.4...0.95)
            )
        }
    }

    // MARK: Shapes. Sizes are shares of the longest side.

    /// Moves with the layer. What leaves on one side comes back on the other, just outside the photo so that nothing pops up.
    private mutating func anywhere(_ margin: Double, _ moved: Double) -> Double {
        let share = random.next(0...1) + (moved - 0.5) / (1 + 2 * margin)
        return (share - share.rounded(.down)) * (1 + 2 * margin) - margin
    }

    private mutating func anywhere() -> CGPoint {
        let (x, y) = (anywhere(0.08, light.x / frame.width), anywhere(0.08, light.y / frame.height))
        return CGPoint(x: x * frame.width, y: y * frame.height)
    }

    /// A place on the line from the light through the middle of the photo. 1 is the middle.
    private func across(_ share: Double) -> CGPoint {
        CGPoint(x: light.x + (frame.midX - light.x) * share, y: light.y + (frame.midY - light.y) * share)
    }

    private func glow(_ place: CGPoint, _ radius: Double, _ color: Color, _ alpha: Double) {
        let falloff = [(0.0, 1.0), (0.12, 0.8), (0.25, 0.52), (0.4, 0.27), (0.6, 0.09), (0.8, 0.02), (1, 0)]
        radial(place, radius, falloff.map { ($0.0, color, $0.1 * alpha) })
    }

    private func spot(_ place: CGPoint, _ radius: Double, _ color: Color, _ alpha: Double, edge: Double) {
        radial(place, radius, [(0, color, alpha * 0.8), (max(0.01, 1 - edge), color, alpha), (1, color, 0)])
    }

    /// Thin, and faint toward its ends.
    private func line(_ place: CGPoint, _ angle: Double, _ length: Double, _ thickness: Double, _ color: Color, _ alpha: Double) {
        stretched(place, angle, thickness / max(length, 0.0001)) { glow(place, length, color, alpha) }
    }

    private func stretched(_ place: CGPoint, _ angle: Double, _ thinness: Double, _ work: () -> Void) {
        context.saveGState()
        context.translateBy(x: place.x, y: place.y)
        context.rotate(by: angle)
        context.scaleBy(x: 1, y: thinness)
        context.translateBy(x: -place.x, y: -place.y)
        work()
        context.restoreGState()
    }

    /// Red outside and violet inside.
    private func rainbow(_ place: CGPoint, _ radius: Double, _ width: Double, _ alpha: Double) {
        let start = max(0.01, 1 - width / radius)
        let colors = (0...8).map { step -> (Double, Color, Double) in
            let share = Double(step) / 8
            return (start + (1 - start) * share, Self.hue(0.78 * (1 - share), 0.75), alpha * min(1, 2.2 * sin(share * .pi)))
        }
        radial(place, radius, [(0, colors[0].1, 0)] + colors)
    }

    private func radial(_ place: CGPoint, _ radius: Double, _ stops: [(Double, Color, Double)]) {
        guard radius > 0, let gradient = gradient(stops) else { return }
        context.drawRadialGradient(gradient, startCenter: place, startRadius: 0, endCenter: place, endRadius: radius * Self.side, options: [])
    }

    private func gradient(_ stops: [(Double, Color, Double)]) -> CGGradient? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let parts = stops.flatMap { [$0.1.red, $0.1.green, $0.1.blue, min(1, max(0, $0.2))].map { CGFloat($0) } }
        return CGGradient(colorSpace: space, colorComponents: parts, locations: stops.map { CGFloat($0.0) }, count: stops.count)
    }

    private static func hue(_ hue: Double, _ saturation: Double) -> Color {
        func part(_ offset: Double) -> Double {
            let place = (hue * 6 + offset).truncatingRemainder(dividingBy: 6)
            return 1 - saturation * (1 - min(1, max(0, abs(place - 3) - 1)))
        }
        return (part(0), part(4), part(2))
    }

    /// Gives the same numbers every time, so a photo opens as it was saved.
    private struct Dice {
        var state: UInt64

        mutating func next(_ range: ClosedRange<Double>) -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            value ^= value >> 31
            return range.lowerBound + (range.upperBound - range.lowerBound) * Double(value >> 11) / Double(1 << 53)
        }
    }
}
