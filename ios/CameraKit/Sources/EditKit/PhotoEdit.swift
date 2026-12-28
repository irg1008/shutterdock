import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Everything changed in a photo. Saved next to it, so that it can be changed again later.
public struct PhotoEdit: Codable, Equatable, Sendable {
    public var color = ColorEdit()
    /// The name of a look, kept outside.
    public var look: String?
    public var strength = 1.0
    public var crop = Crop()
    public var effects = Effects()
    /// From 0 to 1.
    public var sharpness = 0.0
    public var vignette = 0.0

    public init() {}

    /// Edits saved by earlier versions lack what was added since.
    public init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        color = try saved.decodeIfPresent(ColorEdit.self, forKey: .color) ?? color
        look = try saved.decodeIfPresent(String.self, forKey: .look)
        strength = try saved.decodeIfPresent(Double.self, forKey: .strength) ?? strength
        crop = try saved.decodeIfPresent(Crop.self, forKey: .crop) ?? crop
        effects = try saved.decodeIfPresent(Effects.self, forKey: .effects) ?? effects
        sharpness = try saved.decodeIfPresent(Double.self, forKey: .sharpness) ?? sharpness
        vignette = try saved.decodeIfPresent(Double.self, forKey: .vignette) ?? vignette
    }

    /// Such as "Look Mono, effects, crop".
    public var summary: String {
        var parts: [String] = []
        if let look, strength > 0 { parts.append("look " + (look.split(separator: ":", maxSplits: 1).last ?? "").replacing(".cube", with: "")) }
        if color != ColorEdit() { parts.append("light and color") }
        if effects != Effects() || vignette > 0 { parts.append("effects") }
        if sharpness > 0 { parts.append("sharpness") }
        if crop != Crop() { parts.append("crop") }
        let text = parts.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// The cube must be the one for this edit's colors and look.
    public func apply(to image: CIImage, cube: Cube) -> CIImage {
        var result = image
        let filter = CIFilter.colorCubeWithColorSpace()
        filter.inputImage = result
        filter.cubeDimension = Float(cube.size)
        filter.cubeData = cube.data
        filter.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        result = filter.outputImage ?? result
        result = crop.apply(to: result)
        let extent = result.extent
        if sharpness > 0 {
            let filter = CIFilter.sharpenLuminance()
            filter.inputImage = result.clampedToExtent()
            filter.sharpness = Float(1.5 * sharpness)
            // The same look at every size.
            filter.radius = Float(max(1, max(extent.width, extent.height) / 1500))
            result = filter.outputImage?.cropped(to: extent) ?? result
        }
        result = effects.apply(to: result)
        if vignette > 0 {
            let filter = CIFilter.vignetteEffect()
            filter.inputImage = result
            filter.center = CGPoint(x: extent.midX, y: extent.midY)
            filter.radius = Float(hypot(extent.width, extent.height) / 2)
            filter.intensity = Float(vignette)
            filter.falloff = 0.5
            result = filter.outputImage?.cropped(to: extent) ?? result
        }
        return result
    }
}

/// Which part of the photo to keep. It always lies inside the photo, whatever the numbers.
public struct Crop: Codable, Equatable, Sendable {
    /// Width divided by height. Nil keeps the photo's own shape.
    public var aspect: Double?
    /// Quarter turns to the right.
    public var turns = 0
    public var isFlipped = false
    /// In degrees.
    public var angle = 0.0
    public var zoom = 1.0
    /// How far from the middle, from -1 to 1. Right and up are positive.
    public var x = 0.0
    public var y = 0.0

    public init() {}

    public func apply(to photo: CIImage) -> CIImage {
        var image = photo
        if isFlipped { image = image.transformed(by: CGAffineTransform(scaleX: -1, y: 1)) }
        if turns % 4 != 0 { image = image.transformed(by: CGAffineTransform(rotationAngle: -.pi / 2 * Double(turns))) }
        let whole = image.extent
        let radians = angle * .pi / 180
        let (cosine, sine) = (abs(cos(radians)), abs(sin(radians)))
        let shape = aspect ?? whole.width / whole.height
        var width = shape > whole.width / whole.height ? whole.width : whole.height * shape
        var height = width / shape
        // A turned frame needs more room around it.
        let fit = min(1, whole.width / (width * cosine + height * sine), whole.height / (width * sine + height * cosine))
        width *= fit / max(1, zoom)
        height *= fit / max(1, zoom)
        if angle != 0 {
            // Turning softens the photo's edge, which would show as a dark pixel in a corner.
            width = max(1, width - 3)
            height = max(1, height - 3)
        }
        let (across, along) = (width * cosine + height * sine, width * sine + height * cosine)
        let center = CGPoint(
            x: whole.midX + min(1, max(-1, x)) * (whole.width - across) / 2,
            y: whole.midY + min(1, max(-1, y)) * (whole.height - along) / 2
        )
        image = image.transformed(by: CGAffineTransform(translationX: -center.x, y: -center.y))
        if angle != 0 { image = image.transformed(by: CGAffineTransform(rotationAngle: -radians)) }
        let frame = CGRect(
            x: (-width / 2).rounded(.up), y: (-height / 2).rounded(.up),
            width: max(1, width.rounded(.down)), height: max(1, height.rounded(.down))
        )
        return image.cropped(to: frame).transformed(by: CGAffineTransform(translationX: -frame.minX, y: -frame.minY))
    }
}

public enum PhotoFile {
    /// Upright, and no larger than asked. RAW files go through Apple's own conversion.
    public static func open(_ url: URL, longestSide: Double? = nil) -> CIImage? {
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .rawImage) == true, let raw = CIRAWFilter(imageURL: url) {
            let size = raw.nativeSize
            if let longestSide, max(size.width, size.height) > 0 {
                raw.scaleFactor = Float(min(1, longestSide / max(size.width, size.height)))
            }
            if let image = raw.outputImage { return image }
        }
        guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { return nil }
        guard let longestSide else { return image }
        return image.fitted(to: longestSide)
    }

    /// Keeps what the original says about how and when it was taken.
    public static func write(_ image: CIImage, like original: CIImage, to url: URL, with context: CIContext) throws {
        var details = original.properties
        details[kCGImagePropertyOrientation as String] = 1
        if var tiff = details[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
            tiff[kCGImagePropertyTIFFOrientation as String] = 1
            details[kCGImagePropertyTIFFDictionary as String] = tiff
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        try context.writeJPEGRepresentation(
            of: image.settingProperties(details), to: url, colorSpace: space, options: [quality: 0.95]
        )
    }
}

extension CIImage {
    public func fitted(to longestSide: Double) -> CIImage {
        let scale = longestSide / max(extent.width, extent.height)
        guard scale < 1 else { return self }
        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = clampedToExtent()
        filter.scale = Float(scale)
        let size = CGRect(x: 0, y: 0, width: (extent.width * scale).rounded(.down), height: (extent.height * scale).rounded(.down))
        return filter.outputImage?.cropped(to: size) ?? self
    }
}
