import CoreImage
import CoreImage.CIFilterBuiltins

/// Light, weather and lens effects, one on top of the other.
public struct Lens: Codable, Equatable, Sendable {
    public var layers: [LensLayer] = []
    /// Lights saved by earlier versions, which lay on the part of the photo that is kept. Now they lie on the whole photo.
    var isOnFrame = false

    public init() {}

    private enum Keys: String, CodingKey { case layers, anchor, rays, flare, streaks, swirl, softEdges, fringe, lightX, lightY }

    /// Before there were layers, each effect was one number, and they shared a light.
    public init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: Keys.self)
        isOnFrame = !saved.contains(.anchor)
        if let layers = try saved.decodeIfPresent([LensLayer].self, forKey: .layers) {
            self.layers = layers
            isOnFrame = isOnFrame && !layers.isEmpty
            return
        }
        let old: [(Keys, LensLayer.Kind)] = [
            (.swirl, .swirl), (.softEdges, .softEdges), (.fringe, .fringe), (.streaks, .streaks), (.rays, .rays), (.flare, .flare),
        ]
        for (key, kind) in old {
            guard let strength = try saved.decodeIfPresent(Double.self, forKey: key), strength > 0 else { continue }
            var layer = LensLayer(kind)
            layer.strength = strength
            layer.x = try saved.decodeIfPresent(Double.self, forKey: .lightX) ?? layer.x
            layer.y = try saved.decodeIfPresent(Double.self, forKey: .lightY) ?? layer.y
            layers.append(layer)
        }
        isOnFrame = isOnFrame && !layers.isEmpty
    }

    public func encode(to encoder: any Encoder) throws {
        var saved = encoder.container(keyedBy: Keys.self)
        try saved.encode(layers, forKey: .layers)
        if !isOnFrame { try saved.encode("photo", forKey: .anchor) }
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    var isOn: Bool { layers.contains(where: \.isOn) }
    private var bends: [LensLayer] { layers.filter { $0.isOn && !$0.kind.isLight } }

    /// Bends the edges of the part that is kept. Light then falls on it.
    func bend(_ image: CIImage, place: (LensLayer) -> CGPoint) -> CIImage {
        let frame = image.extent
        return bends.isEmpty ? image : bends.reduce(image) { $1.bend($0, frame, place($1)) }.cropped(to: frame)
    }

    /// All lights of the whole photo, on black, or nil without any. Every light reads the photo without the others.
    /// Sizes follow the photo's, so that the small preview looks like the finished photo.
    func light(on image: CIImage) -> CIImage? {
        let lights = layers.filter { $0.isOn && $0.kind.isLight }
        guard !lights.isEmpty else { return nil }
        let frame = image.extent
        // Light is soft, so all of it is made on one small copy of the photo. Several lights on a large photo would take many times longer.
        let scale = min(1, 1500 / max(frame.width, frame.height))
        let size = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
        let small = image.clampedToExtent().transformed(by: CGAffineTransform(scaleX: scale, y: scale), highQualityDownsample: true)
            .cropped(to: size).insertingIntermediate()
        var light = lights.compactMap { $0.shine(on: small, size) }
            .reduce(CIImage(color: .black).cropped(to: size)) { LensLayer.screen($1, over: $0) }
            .cropped(to: size).insertingIntermediate()
        // Blurs and lights in one drawing of a large photo take Core Image up to ten seconds, and one after the other takes less than one.
        if !bends.isEmpty, scale < 0.5, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let drawn = Self.context.createCGImage(light, from: size.integral, format: .RGBAh, colorSpace: space)
        {
            light = CIImage(cgImage: drawn).transformed(by: CGAffineTransform(translationX: size.integral.minX, y: size.integral.minY))
                .cropped(to: size)
        }
        return light.clampedToExtent().transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)).cropped(to: frame)
    }
}

extension LensLayer {
    func bend(_ image: CIImage, _ frame: CGRect, _ place: CGPoint) -> CIImage {
        let middle = CGPoint(x: frame.minX + frame.width * place.x, y: frame.minY + frame.height * place.y)
        return switch kind {
        case .swirl: addSwirl(to: image, frame, around: middle)
        case .softEdges: soften(image, frame, around: middle)
        default: addFringe(to: image, frame, around: middle)
        }
    }

    /// The light alone, on black.
    func shine(on photo: CIImage, _ frame: CGRect) -> CIImage? {
        let blur = 25 * softness
        // How strong each light is in red, green and blue.
        let (light, gain): (CIImage, SIMD3<Double>) = switch kind {
        case .rays: (rays(through: photo, blur), [1.5, 1.3, 0.93])
        case .streaks: (stretchedLights(of: photo, [turn], blur), [1.75, 3, 5])
        case .cross: (stretchedLights(of: photo, [turn + 45, turn - 45], blur), [4, 3.8, 3.4])
        default: (drawing(over: frame, blur), [1, 1, 1])
        }
        return colored(light, gain)?.cropped(to: frame)
    }

    /// With a color of its own, only the brightness of the light counts.
    private func colored(_ light: CIImage, _ gain: SIMD3<Double>) -> CIImage? {
        guard let tint, let most = tint.max(), most > 0, tint.count == 3 else {
            return Self.tinted(light, gain.x * strength, gain.y * strength, gain.z * strength)
        }
        let filter = CIFilter.colorMatrix()
        filter.inputImage = light
        func row(_ part: Double) -> CIVector {
            let factor = part / most * gain.max() * 1.15 * strength
            return CIVector(x: 0.3 * factor, y: 0.45 * factor, z: 0.25 * factor)
        }
        (filter.rVector, filter.gVector, filter.bVector) = (row(tint[0]), row(tint[1]), row(tint[2]))
        let limit = CIFilter.colorClamp()
        limit.inputImage = filter.outputImage
        return limit.outputImage
    }

    private func light(in frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + frame.width * x, y: frame.minY + frame.height * y)
    }

    /// The light drawn for this layer, stretched over the photo.
    private func drawing(over frame: CGRect, _ blur: Double) -> CIImage {
        guard let picture = LensDrawing.picture(of: self, shape: frame.size) else { return CIImage.empty() }
        var image = CIImage(cgImage: picture)
        let whole = image.extent
        let radius = blur + LensDrawing.blur(of: kind)
        if radius > 0 { image = image.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: whole) }
        return image.clampedToExtent().transformed(by: CGAffineTransform(translationX: frame.minX, y: frame.minY)
            .scaledBy(x: frame.width / whole.width, y: frame.height / whole.height)).cropped(to: frame)
    }

    // MARK: Edges

    private func addSwirl(to image: CIImage, _ frame: CGRect, around middle: CGPoint) -> CIImage {
        let turned = small(image, 1600) { image, scale in
            let center = CGPoint(x: middle.x * scale, y: middle.y * scale)
            return smear(image.clampedToExtent(), steps: 6) { step in
                let angle = 0.2 * strength * pow(0.5, Double(step + 2))
                return (Self.around(center) { $0.rotated(by: angle) }, Self.around(center) { $0.rotated(by: -angle) })
            }
        }
        let filter = CIFilter.blendWithAlphaMask()
        filter.inputImage = turned.cropped(to: frame)
        filter.backgroundImage = image
        filter.maskImage = edges(of: frame, around: middle, from: 0.22 * scale, to: 0.65 * scale, CIColor(red: 1, green: 1, blue: 1, alpha: 0))
        return filter.outputImage ?? image
    }

    private func soften(_ image: CIImage, _ frame: CGRect, around middle: CGPoint) -> CIImage {
        let filter = CIFilter.maskedVariableBlur()
        filter.inputImage = image.clampedToExtent()
        filter.mask = edges(of: frame, around: middle, from: 0.25 * scale, to: 0.8 * scale, .black)
        filter.radius = Float(max(frame.width, frame.height) * 0.012 * strength)
        return filter.outputImage?.cropped(to: frame) ?? image
    }

    private func addFringe(to image: CIImage, _ frame: CGRect, around center: CGPoint) -> CIImage {
        let factor = 1 + 0.007 * strength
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

    /// White away from a point. The distances are shares of the way from the middle to a corner.
    private func edges(of frame: CGRect, around center: CGPoint, from start: Double, to end: Double, _ middle: CIColor) -> CIImage? {
        let filter = CIFilter.radialGradient()
        let corner = hypot(frame.width, frame.height) / 2
        filter.center = center
        filter.radius0 = Float(corner * start)
        filter.radius1 = Float(corner * end)
        filter.color0 = middle
        filter.color1 = .white
        return filter.outputImage?.cropped(to: frame)
    }

    // MARK: Light

    /// The small bright lights of the photo, pulled into lines.
    private func stretchedLights(of image: CIImage, _ angles: [Double], _ soft: Double) -> CIImage {
        small(image, 1000) { image, _ in
            let side = max(image.extent.width, image.extent.height)
            let bright = Self.lights(of: image, above: 0.6)
            // Leaves out large bright areas, such as the sky, which would shine all over.
            let less = CIFilter.subtractBlendMode()
            let around = bright.clampedToExtent().applyingGaussianBlur(sigma: side * 0.02).cropped(to: image.extent)
            less.inputImage = Self.tinted(around, 1.5, 1.5, 1.5)
            less.backgroundImage = bright
            let limit = CIFilter.colorClamp()
            limit.inputImage = less.outputImage
            let start = limit.outputImage?.composited(over: .black)
            let lines = angles.reduce(nil as CIImage?) { lines, angle in
                let blur = CIFilter.motionBlur()
                blur.inputImage = start
                blur.radius = Float(side * 0.12 * scale)
                blur.angle = Float(angle * .pi / 180)
                guard let lines else { return blur.outputImage }
                let both = CIFilter.maximumCompositing()
                (both.inputImage, both.backgroundImage) = (blur.outputImage, lines)
                return both.outputImage
            }
            return Self.softer(lines ?? image, soft)
        }
    }

    private func rays(through image: CIImage, _ soft: Double) -> CIImage {
        small(image, 1000) { image, _ in
            let light = self.light(in: image.extent)
            let near = CIFilter.radialGradient()
            near.center = light
            near.radius0 = 0
            // From outside the photo, it has to reach further.
            let outside = hypot(max(0, -x, x - 1) * image.extent.width, max(0, -y, y - 1) * image.extent.height)
            near.radius1 = Float(max(image.extent.width, image.extent.height) * 0.55 * scale + outside)
            (near.color0, near.color1) = (.white, .black)
            let filter = CIFilter.multiplyCompositing()
            filter.inputImage = near.outputImage?.cropped(to: image.extent)
            filter.backgroundImage = Self.lights(of: image, above: 0.25)
            let start = (filter.outputImage ?? image).composited(over: .black)
            let shine = smear(start, steps: 7) { step in
                let factor = 1 + 0.9 * pow(0.5, Double(step + 1))
                return (.identity, Self.around(light) { $0.scaledBy(x: factor, y: factor) })
            }
            return Self.softer(shine, soft)
        }
    }

    private static func softer(_ image: CIImage, _ radius: Double) -> CIImage {
        radius > 0 ? image.applyingGaussianBlur(sigma: radius) : image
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

    static func screen(_ light: CIImage?, over image: CIImage) -> CIImage {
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
