import CoreImage
import CoreImage.CIFilterBuiltins

/// Effects of light and film. Unlike colors, they depend on where a pixel is, so a LUT can't hold them.
/// All go from 0 to 1, except haze.
public struct Effects: Codable, Equatable, Sendable {
    /// From -1, which clears haze, to 1, which adds it.
    public var haze = 0.0
    public var glow = 0.0
    /// The red ring that film shows around bright lights.
    public var halation = 0.0
    public var leak = 0.0
    public var grain = 0.0

    public init() {}

    /// Sizes follow the photo's, so that the small preview looks like the finished photo.
    func apply(to image: CIImage) -> CIImage {
        let frame = image.extent
        let side = max(frame.width, frame.height)
        var result = image
        if haze > 0 { result = addHaze(to: result, frame) }
        if haze < 0 { result = clearHaze(in: result, side) }
        if halation > 0 { result = addHalation(to: result, side) }
        if glow > 0 {
            let filter = CIFilter.bloom()
            filter.inputImage = result.clampedToExtent()
            filter.radius = Float(side * 0.012)
            filter.intensity = Float(glow)
            result = filter.outputImage ?? result
        }
        if leak > 0 { result = addLeak(to: result, frame) }
        if grain > 0 { result = addGrain(to: result, side) }
        return result.cropped(to: frame)
    }

    /// Haze is thickest far away, which in most photos is higher up.
    private func addHaze(to image: CIImage, _ frame: CGRect) -> CIImage {
        let mask = CIFilter.linearGradient()
        mask.point0 = CGPoint(x: frame.midX, y: frame.minY)
        mask.point1 = CGPoint(x: frame.midX, y: frame.minY + frame.height * 0.75)
        mask.color0 = CIColor(red: 1, green: 1, blue: 1, alpha: 0.2 * haze)
        mask.color1 = CIColor(red: 1, green: 1, blue: 1, alpha: 0.75 * haze)
        let filter = CIFilter.blendWithAlphaMask()
        filter.inputImage = CIImage(color: CIColor(red: 0.84, green: 0.87, blue: 0.9)).cropped(to: frame)
        filter.backgroundImage = image
        filter.maskImage = mask.outputImage?.cropped(to: frame)
        return filter.outputImage ?? image
    }

    /// Brings back the contrast between large areas, which haze hides first.
    private func clearHaze(in image: CIImage, _ side: Double) -> CIImage {
        let local = CIFilter.unsharpMask()
        local.inputImage = image.clampedToExtent()
        local.radius = Float(side * 0.03)
        local.intensity = Float(-haze * 0.6)
        let color = CIFilter.colorControls()
        color.inputImage = local.outputImage
        color.saturation = Float(1 - haze * 0.2)
        return color.outputImage ?? image
    }

    private func addHalation(to image: CIImage, _ side: Double) -> CIImage {
        // Keeps only what is brighter than half of all light.
        let lights = CIFilter.colorMatrix()
        lights.inputImage = image.clampedToExtent()
        lights.rVector = CIVector(x: 0.6, y: 1.2, z: 0.2)
        lights.gVector = CIVector(x: 0.15, y: 0.3, z: 0.05)
        lights.bVector = CIVector(x: 0.03, y: 0.06, z: 0.01)
        lights.biasVector = CIVector(x: -1, y: -0.25, z: -0.05)
        let limit = CIFilter.colorClamp()
        limit.inputImage = lights.outputImage
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = limit.outputImage
        blur.radius = Float(side * 0.01)
        return screen(blur.outputImage, over: image, halation)
    }

    private func addLeak(to image: CIImage, _ frame: CGRect) -> CIImage {
        let light = CIFilter.radialGradient()
        light.center = CGPoint(x: frame.maxX + frame.width * 0.05, y: frame.minY + frame.height * 0.7)
        light.radius0 = 0
        light.radius1 = Float(max(frame.width, frame.height) * 0.6)
        light.color0 = CIColor(red: 1, green: 0.5, blue: 0.15)
        light.color1 = CIColor(red: 0, green: 0, blue: 0)
        return screen(light.outputImage, over: image, leak)
    }

    private func screen(_ light: CIImage?, over image: CIImage, _ amount: Double) -> CIImage {
        let dim = CIFilter.colorMatrix()
        dim.inputImage = light
        dim.rVector = CIVector(x: amount, y: 0, z: 0)
        dim.gVector = CIVector(x: 0, y: amount, z: 0)
        dim.bVector = CIVector(x: 0, y: 0, z: amount)
        let filter = CIFilter.screenBlendMode()
        filter.inputImage = dim.outputImage
        filter.backgroundImage = image
        return filter.outputImage ?? image
    }

    private func addGrain(to image: CIImage, _ side: Double) -> CIImage {
        // The noise's alpha is as random as its colors, and is the one value that isn't scaled by itself.
        let grey = CIFilter.colorMatrix()
        grey.inputImage = CIFilter.randomGenerator().outputImage
        let strength = 0.6 * grain
        let vector = CIVector(x: 0, y: 0, z: 0, w: strength)
        (grey.rVector, grey.gVector, grey.bVector) = (vector, vector, vector)
        grey.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        let middle = 0.5 - strength / 2
        grey.biasVector = CIVector(x: middle, y: middle, z: middle, w: 1)
        let scale = max(1, side / 1800)
        let filter = CIFilter.softLightBlendMode()
        filter.inputImage = grey.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        filter.backgroundImage = image
        return filter.outputImage ?? image
    }
}
