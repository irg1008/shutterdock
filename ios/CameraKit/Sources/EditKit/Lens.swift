import CoreImage
import CoreImage.CIFilterBuiltins

/// What special lenses do to light and to the edges of a photo. All go from 0 to 1.
public struct Lens: Codable, Equatable, Sendable {
    /// Light that shines from one point through the bright parts of the photo.
    public var rays = 0.0
    /// Light that bounces inside the lens.
    public var flare = 0.0
    /// Blue lines through small lights, as in films shot with wide lenses.
    public var streaks = 0.0
    /// The turning blur of some old lenses.
    public var swirl = 0.0
    public var softEdges = 0.0
    /// Red and blue that part toward the edges.
    public var fringe = 0.0
    /// Where rays and flare come from, from 0 to 1 across the part that is kept. Right and up are positive.
    public var lightX = 0.7
    public var lightY = 0.85

    public init() {}

    /// Whether it has a light to place.
    public var hasLight: Bool { rays > 0 || flare > 0 }

    /// The place of the light alone changes nothing.
    var isOn: Bool { hasLight || [streaks, swirl, softEdges, fringe].contains { $0 > 0 } }

    /// Sizes follow the photo's, so that the small preview looks like the finished photo.
    func apply(to image: CIImage) -> CIImage {
        guard isOn else { return image }
        let frame = image.extent
        var result = image
        if swirl > 0 { result = addSwirl(to: result, frame) }
        if softEdges > 0 { result = soften(result, frame) }
        if fringe > 0 { result = addFringe(to: result, frame) }
        if streaks > 0 { result = addStreaks(to: result, frame) }
        if rays > 0 { result = addRays(to: result, frame) }
        if flare > 0 { result = addFlare(to: result, frame) }
        return result.cropped(to: frame)
    }

    private func light(in frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + frame.width * lightX, y: frame.minY + frame.height * lightY)
    }

    // MARK: Edges

    private func addSwirl(to image: CIImage, _ frame: CGRect) -> CIImage {
        let turned = small(image, 1600) { image, scale in
            let center = CGPoint(x: frame.midX * scale, y: frame.midY * scale)
            return smear(image.clampedToExtent(), steps: 6) { step in
                let angle = 0.2 * swirl * pow(0.5, Double(step + 2))
                return (Self.around(center) { $0.rotated(by: angle) }, Self.around(center) { $0.rotated(by: -angle) })
            }
        }
        let filter = CIFilter.blendWithAlphaMask()
        filter.inputImage = turned.cropped(to: frame)
        filter.backgroundImage = image
        filter.maskImage = edges(of: frame, from: 0.22, to: 0.65, CIColor(red: 1, green: 1, blue: 1, alpha: 0))
        return filter.outputImage ?? image
    }

    private func soften(_ image: CIImage, _ frame: CGRect) -> CIImage {
        let filter = CIFilter.maskedVariableBlur()
        filter.inputImage = image.clampedToExtent()
        filter.mask = edges(of: frame, from: 0.25, to: 0.8, .black)
        filter.radius = Float(max(frame.width, frame.height) * 0.012 * softEdges)
        return filter.outputImage?.cropped(to: frame) ?? image
    }

    private func addFringe(to image: CIImage, _ frame: CGRect) -> CIImage {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let factor = 1 + 0.007 * fringe
        func part(_ x: Double, _ y: Double, _ z: Double, scale: Double) -> CIImage? {
            let filter = CIFilter.colorMatrix()
            filter.inputImage = image.clampedToExtent().transformed(by: Self.around(center) { $0.scaledBy(x: scale, y: scale) })
            filter.rVector = CIVector(x: x, y: 0, z: 0)
            filter.gVector = CIVector(x: 0, y: y, z: 0)
            filter.bVector = CIVector(x: 0, y: 0, z: z)
            return filter.outputImage
        }
        // Each has a color that the others lack, so the brightest of them is all three together.
        func joined(_ one: CIImage?, _ other: CIImage?) -> CIImage? {
            let filter = CIFilter.maximumCompositing()
            (filter.inputImage, filter.backgroundImage) = (one, other)
            return filter.outputImage
        }
        let red = part(1, 0, 0, scale: factor), green = part(0, 1, 0, scale: 1), blue = part(0, 0, 1, scale: 1 / factor)
        return joined(red, joined(green, blue))?.cropped(to: frame) ?? image
    }

    /// White toward the corners. The distances are shares of the way there.
    private func edges(of frame: CGRect, from start: Double, to end: Double, _ middle: CIColor) -> CIImage? {
        let filter = CIFilter.radialGradient()
        let corner = hypot(frame.width, frame.height) / 2
        filter.center = CGPoint(x: frame.midX, y: frame.midY)
        filter.radius0 = Float(corner * start)
        filter.radius1 = Float(corner * end)
        filter.color0 = middle
        filter.color1 = .white
        return filter.outputImage?.cropped(to: frame)
    }

    // MARK: Light

    private func addStreaks(to image: CIImage, _ frame: CGRect) -> CIImage {
        let lines = small(image, 1000) { image, _ in
            let side = max(image.extent.width, image.extent.height)
            let bright = Self.lights(of: image, above: 0.6)
            // Leaves out large bright areas, such as the sky, which would turn all blue.
            let less = CIFilter.subtractBlendMode()
            let around = bright.clampedToExtent().applyingGaussianBlur(sigma: side * 0.02).cropped(to: image.extent)
            less.inputImage = Self.tinted(around, 1.5, 1.5, 1.5)
            less.backgroundImage = bright
            let limit = CIFilter.colorClamp()
            limit.inputImage = less.outputImage
            let blur = CIFilter.motionBlur()
            blur.inputImage = limit.outputImage?.composited(over: .black)
            blur.radius = Float(side * 0.12)
            blur.angle = 0
            return blur.outputImage ?? image
        }
        return Self.screen(Self.tinted(lines, 1.75 * streaks, 3 * streaks, 5 * streaks), over: image)
    }

    private func addRays(to image: CIImage, _ frame: CGRect) -> CIImage {
        let shine = small(image, 1000) { image, _ in
            let light = self.light(in: image.extent)
            let near = CIFilter.radialGradient()
            near.center = light
            near.radius0 = 0
            near.radius1 = Float(max(image.extent.width, image.extent.height) * 0.55)
            (near.color0, near.color1) = (.white, .black)
            let filter = CIFilter.multiplyCompositing()
            filter.inputImage = near.outputImage?.cropped(to: image.extent)
            filter.backgroundImage = Self.lights(of: image, above: 0.25)
            let start = (filter.outputImage ?? image).composited(over: .black)
            return smear(start, steps: 7) { step in
                let factor = 1 + 0.9 * pow(0.5, Double(step + 1))
                return (.identity, Self.around(light) { $0.scaledBy(x: factor, y: factor) })
            }
        }
        return Self.screen(Self.tinted(shine, 1.5 * rays, 1.3 * rays, 0.93 * rays), over: image)
    }

    private func addFlare(to image: CIImage, _ frame: CGRect) -> CIImage {
        let side = max(frame.width, frame.height)
        let light = self.light(in: frame)
        var result = image
        func add(_ place: CGPoint, _ size: Double, edge: Double, _ red: Double, _ green: Double, _ blue: Double) {
            let filter = CIFilter.radialGradient()
            filter.center = place
            filter.radius0 = Float(side * size * (1 - edge))
            filter.radius1 = Float(side * size)
            (filter.color0, filter.color1) = (.white, .black)
            result = Self.screen(Self.tinted(filter.outputImage, red * flare, green * flare, blue * flare), over: result)
        }
        // The glow around the light, brighter toward its middle.
        add(light, 0.45, edge: 1, 0.2, 0.11, 0.05)
        add(light, 0.2, edge: 1, 0.3, 0.2, 0.11)
        add(light, 0.07, edge: 1, 1, 0.95, 0.85)
        // Spots on the line from the light through the middle of the photo.
        let spots: [(along: Double, size: Double, edge: Double, color: (Double, Double, Double))] = [
            (0.45, 0.018, 0.3, (0.10, 0.16, 0.06)), (0.8, 0.04, 0.15, (0.05, 0.09, 0.10)), (1.25, 0.025, 0.3, (0.16, 0.09, 0.04)),
            (1.6, 0.075, 0.12, (0.035, 0.06, 0.08)), (1.95, 0.03, 0.2, (0.09, 0.05, 0.12)), (2.3, 0.12, 0.1, (0.05, 0.035, 0.02)),
        ]
        for spot in spots {
            let place = CGPoint(x: light.x + (frame.midX - light.x) * spot.along, y: light.y + (frame.midY - light.y) * spot.along)
            add(place, spot.size, edge: spot.edge, spot.color.0, spot.color.1, spot.color.2)
        }
        return result
    }

    /// How much brighter than the limit each pixel is, in grey.
    private static func lights(of image: CIImage, above limit: Double) -> CIImage {
        let filter = CIFilter.colorMatrix()
        filter.inputImage = image
        let gain = 1 / (1 - limit)
        let vector = CIVector(x: 0.2126 * gain, y: 0.7152 * gain, z: 0.0722 * gain)
        (filter.rVector, filter.gVector, filter.bVector) = (vector, vector, vector)
        filter.biasVector = CIVector(x: -limit * gain, y: -limit * gain, z: -limit * gain, w: 0)
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = filter.outputImage
        return clamp.outputImage?.cropped(to: image.extent) ?? image
    }

    private static func tinted(_ image: CIImage?, _ red: Double, _ green: Double, _ blue: Double) -> CIImage? {
        let filter = CIFilter.colorMatrix()
        filter.inputImage = image
        filter.rVector = CIVector(x: red, y: 0, z: 0)
        filter.gVector = CIVector(x: 0, y: green, z: 0)
        filter.bVector = CIVector(x: 0, y: 0, z: blue)
        let limit = CIFilter.colorClamp()
        limit.inputImage = filter.outputImage
        return limit.outputImage
    }

    private static func screen(_ light: CIImage?, over image: CIImage) -> CIImage {
        let filter = CIFilter.screenBlendMode()
        filter.inputImage = light
        filter.backgroundImage = image
        return filter.outputImage ?? image
    }

    // MARK: Drawing fast

    /// Works on a small copy, since blurs hide that, and brings the result back to full size.
    private func small(_ image: CIImage, _ longestSide: Double, _ work: (CIImage, _ scale: Double) -> CIImage) -> CIImage {
        let frame = image.extent
        let scale = min(1, longestSide / max(frame.width, frame.height))
        let size = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
        let tiny = scale < 1
            ? image.clampedToExtent().transformed(by: CGAffineTransform(scaleX: scale, y: scale), highQualityDownsample: true).cropped(to: size)
            : image
        // Drawn once, although each step below reads it twice.
        let result = work(tiny.insertingIntermediate(), scale)
        return scale < 1 ? result.transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)) : result
    }

    /// Mixes an image with moved copies of itself. Each step doubles how many there are, so a few steps look smooth.
    private func smear(_ image: CIImage, steps: Int, _ moves: (Int) -> (CGAffineTransform, CGAffineTransform)) -> CIImage {
        (0..<steps).reduce(image) { image, step in
            let (one, other) = moves(step)
            let filter = CIFilter.dissolveTransition()
            filter.inputImage = image.transformed(by: one)
            filter.targetImage = image.transformed(by: other)
            filter.time = 0.5
            // Without this, Core Image would work out every copy on its own.
            return filter.outputImage?.insertingIntermediate() ?? image
        }
    }

    private static func around(_ point: CGPoint, _ move: (CGAffineTransform) -> CGAffineTransform) -> CGAffineTransform {
        move(CGAffineTransform(translationX: point.x, y: point.y)).translatedBy(x: -point.x, y: -point.y)
    }
}
