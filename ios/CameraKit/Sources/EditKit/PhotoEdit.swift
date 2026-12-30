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
    public var crop = Crop() {
        didSet {
            guard crop.turns != oldValue.turns || crop.isFlipped != oldValue.isFlipped else { return }
            let now = crop
            for index in lens.layers.indices { now.follow(&lens.layers[index], from: oldValue) }
        }
    }
    public var effects = Effects()
    public var lens = Lens()
    /// From 0 to 1.
    public var sharpness = 0.0
    /// The contrast between neighboring areas, from -1, soft, to 1.
    public var clarity = 0.0
    /// From -1, white edges, to 1, dark edges.
    public var vignette = 0.0
    public var frame = Frame()

    public init() {}

    /// Edits saved by earlier versions lack what was added since.
    public init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        color = try saved.decodeIfPresent(ColorEdit.self, forKey: .color) ?? color
        look = try saved.decodeIfPresent(String.self, forKey: .look)
        strength = try saved.decodeIfPresent(Double.self, forKey: .strength) ?? strength
        crop = try saved.decodeIfPresent(Crop.self, forKey: .crop) ?? crop
        effects = try saved.decodeIfPresent(Effects.self, forKey: .effects) ?? effects
        lens = try saved.decodeIfPresent(Lens.self, forKey: .lens) ?? lens
        sharpness = try saved.decodeIfPresent(Double.self, forKey: .sharpness) ?? sharpness
        clarity = try saved.decodeIfPresent(Double.self, forKey: .clarity) ?? clarity
        vignette = try saved.decodeIfPresent(Double.self, forKey: .vignette) ?? vignette
        frame = try saved.decodeIfPresent(Frame.self, forKey: .frame) ?? frame
    }

    /// Such as "Mono". Nil without a look, or with one turned all the way down.
    public var lookName: String? {
        guard let look, strength > 0 else { return nil }
        return String(look.split(separator: ":", maxSplits: 1).last ?? "").replacing(".cube", with: "")
    }

    /// Such as "Look Mono, effects, crop".
    public var summary: String {
        var parts: [String] = []
        if let name = lookName {
            parts.append(String(localized: "look \(Bundle.main.localizedString(forKey: name, value: name, table: nil))", bundle: .main))
        }
        if color != ColorEdit() { parts.append(String(localized: "light and color", bundle: .main)) }
        if effects != Effects() || vignette != 0 { parts.append(String(localized: "effects", bundle: .main)) }
        if lens.isOn { parts.append(String(localized: "lens", bundle: .main)) }
        if sharpness > 0 || clarity != 0 { parts.append(String(localized: "sharpness", bundle: .main)) }
        if crop != Crop() { parts.append(String(localized: "crop", bundle: .main)) }
        if frame.color != nil { parts.append(String(localized: "frame", bundle: .main)) }
        let text = parts.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private func clarified(_ image: CIImage) -> CIImage {
        let frame = image.extent
        let radius = max(frame.width, frame.height) * 0.012
        if clarity > 0 {
            let filter = CIFilter.unsharpMask()
            filter.inputImage = image.clampedToExtent()
            filter.radius = Float(radius)
            filter.intensity = Float(0.7 * clarity)
            return filter.outputImage?.cropped(to: frame) ?? image
        }
        let filter = CIFilter.dissolveTransition()
        filter.inputImage = image
        filter.targetImage = image.clampedToExtent().applyingGaussianBlur(sigma: radius / 2).cropped(to: frame)
        filter.time = Float(-0.55 * clarity)
        return filter.outputImage?.cropped(to: frame) ?? image
    }

    /// What can be used on another photo. How a photo is cropped and what its file says belong to that photo.
    public func pasted(onto other: PhotoEdit, caption: Frame.Caption?) -> PhotoEdit {
        var edit = self
        edit.crop = other.crop
        // Lights go where they were on the first photo, however this one was turned.
        edit.lens = lens
        edit.lens.isOnFrame = false
        if edit.frame.caption != nil { edit.frame.caption = caption }
        return edit
    }

    /// The grade must be the one for this edit.
    public func apply(to image: CIImage, grade: Grade) -> CIImage {
        let photo = crop.oriented(grade.colors.apply(to: image))
        var result = crop.cut(photo)
        let extent = result.extent
        if clarity != 0 { result = clarified(result) }
        if sharpness > 0 {
            let filter = CIFilter.sharpenLuminance()
            filter.inputImage = result.clampedToExtent()
            filter.sharpness = Float(1.5 * sharpness)
            // The same look at every size.
            filter.radius = Float(max(1, max(extent.width, extent.height) / 1500))
            result = filter.outputImage?.cropped(to: extent) ?? result
        }
        result = lens.bend(result) { crop.place(of: $0, in: photo.extent.size) }
        if let light = lens.light(on: photo) { result = LensLayer.screen(crop.cut(light), over: result).cropped(to: extent) }
        result = effects.apply(to: result)
        // On top, so that a black and white look also takes the color out of flares and light leaks.
        if let look = grade.look { result = look.apply(to: result).cropped(to: extent) }
        if vignette > 0 {
            let filter = CIFilter.vignetteEffect()
            filter.inputImage = result
            filter.center = CGPoint(x: extent.midX, y: extent.midY)
            filter.radius = Float(hypot(extent.width, extent.height) / 2)
            filter.intensity = Float(vignette)
            filter.falloff = 0.5
            result = filter.outputImage?.cropped(to: extent) ?? result
        }
        if vignette < 0 {
            let filter = CIFilter.radialGradient()
            let corner = Float(hypot(extent.width, extent.height) / 2)
            filter.center = CGPoint(x: extent.midX, y: extent.midY)
            filter.radius0 = corner * 0.35
            filter.radius1 = corner
            filter.color0 = CIColor(red: 1, green: 1, blue: 1, alpha: 0)
            filter.color1 = CIColor(red: 1, green: 1, blue: 1, alpha: min(1, -vignette))
            result = filter.outputImage?.composited(over: result).cropped(to: extent) ?? result
        }
        return frame.apply(to: result)
    }
}

/// The colors of an edit as tables: its own changes, which come first, and its look, which comes after the effects.
public struct Grade: Sendable {
    let colors: Cube
    let look: Cube?

    /// The look at its full strength, or nil without one.
    public init(_ edit: PhotoEdit, look: Cube?) {
        colors = Cube(edit.color)
        self.look = edit.strength > 0 ? look.map { Cube(ColorEdit(), look: $0, strength: edit.strength) } : nil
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
    /// Tilts the photo, as if the camera had pointed elsewhere, from -1 to 1. Positive widens the top and the right.
    public var vertical = 0.0
    public var horizontal = 0.0
    public var zoom = 1.0
    /// How far from the middle, from -1 to 1. Right and up are positive.
    public var x = 0.0
    public var y = 0.0

    public init() {}

    /// Edits saved by earlier versions lack what was added since.
    public init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        aspect = try saved.decodeIfPresent(Double.self, forKey: .aspect)
        turns = try saved.decodeIfPresent(Int.self, forKey: .turns) ?? turns
        isFlipped = try saved.decodeIfPresent(Bool.self, forKey: .isFlipped) ?? isFlipped
        angle = try saved.decodeIfPresent(Double.self, forKey: .angle) ?? angle
        vertical = try saved.decodeIfPresent(Double.self, forKey: .vertical) ?? vertical
        horizontal = try saved.decodeIfPresent(Double.self, forKey: .horizontal) ?? horizontal
        zoom = try saved.decodeIfPresent(Double.self, forKey: .zoom) ?? zoom
        x = try saved.decodeIfPresent(Double.self, forKey: .x) ?? x
        y = try saved.decodeIfPresent(Double.self, forKey: .y) ?? y
    }

    /// Where a point of the photo ends up. Both go from -1 to 1 across the photo.
    static func tilt(_ point: SIMD2<Double>, by amount: SIMD2<Double>) -> SIMD2<Double> {
        // Large enough that the tilted photo still covers its own frame.
        let scale = 1 + abs(amount.x) + abs(amount.y)
        return point * scale / (1 - amount.x * point.x - amount.y * point.y)
    }

    var tilting: (amount: SIMD2<Double>, scale: Double) {
        let amount = SIMD2(min(1, max(-1, horizontal)), min(1, max(-1, vertical))) * 0.25
        return (amount, 1 + abs(amount.x) + abs(amount.y))
    }

    private func tilted(_ image: CIImage) -> CIImage {
        guard vertical != 0 || horizontal != 0 else { return image }
        let frame = image.extent
        let amount = tilting.amount
        func corner(_ x: Double, _ y: Double) -> CGPoint {
            // A little further out, since the tilted edge is soft.
            let place = Self.tilt(SIMD2(x, y), by: amount) * 1.005
            return CGPoint(x: frame.midX + place.x * frame.width / 2, y: frame.midY + place.y * frame.height / 2)
        }
        let filter = CIFilter.perspectiveTransform()
        filter.inputImage = image
        filter.topLeft = corner(-1, 1)
        filter.topRight = corner(1, 1)
        filter.bottomLeft = corner(-1, -1)
        filter.bottomRight = corner(1, -1)
        return filter.outputImage?.cropped(to: frame) ?? image
    }

    /// The part that is kept, in the photo's own pixels.
    public struct Placement: Equatable, Sendable {
        public let size: CGSize
        /// From the middle of the photo. Right and up are positive.
        public let center: CGPoint
        /// How far the center can go.
        let reach: CGSize
    }

    /// The photo's size is the one after quarter turns.
    public func placement(in whole: CGSize) -> Placement {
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
        let reach = CGSize(width: max(0, whole.width - across) / 2, height: max(0, whole.height - along) / 2)
        let center = CGPoint(x: min(1, max(-1, x)) * reach.width, y: min(1, max(-1, y)) * reach.height)
        return Placement(size: CGSize(width: width, height: height), center: center, reach: reach)
    }

    /// Moves the photo behind its frame along with a finger. The distance is as on a screen, so down is positive.
    public mutating func move(by distance: CGSize, in whole: CGSize, shownWidth: Double) {
        let kept = placement(in: whole)
        let step = inPhoto(distance, scale: shownWidth / kept.size.width)
        center(on: CGPoint(x: kept.center.x - step.x, y: kept.center.y - step.y), in: whole)
    }

    /// Zooms and keeps what is under the fingers there. The place is from the middle of the frame, as on a screen.
    public mutating func zoom(by factor: Double, at place: CGSize, in whole: CGSize, shownWidth: Double) {
        let before = placement(in: whole)
        let old = inPhoto(place, scale: shownWidth / before.size.width)
        // Dragging the edges can go closer than fingers do.
        zoom = min(max(5, zoom), max(1, zoom * factor))
        let new = inPhoto(place, scale: shownWidth / placement(in: whole).size.width)
        center(on: CGPoint(x: before.center.x + old.x - new.x, y: before.center.y + old.y - new.y), in: whole)
    }

    /// The sides of the frame that a finger holds. Right and up are 1, left and down are -1.
    public struct Sides: Equatable, Sendable {
        public let x, y: Double

        public init(x: Double, y: Double) { (self.x, self.y) = (x, y) }
    }

    /// Drags sides of the frame, to any shape. The other sides stay where they are, and it stops at the photo's edge.
    /// The distance is the whole way the finger went, as on a screen.
    public func resized(_ sides: Sides, by distance: CGSize, in whole: CGSize, shownWidth: Double) -> Crop {
        let kept = placement(in: whole)
        let scale = shownWidth / kept.size.width
        let growth = CGSize(width: sides.x * distance.width / scale, height: -sides.y * distance.height / scale)
        let least = min(whole.width, whole.height) * 0.08
        let radians = angle * .pi / 180
        let (cosine, sine) = (abs(cos(radians)), abs(sin(radians)))

        func frame(_ width: Double, _ height: Double) -> (size: CGSize, center: CGPoint) {
            let size = CGSize(
                width: max(min(least, kept.size.width), kept.size.width + width),
                height: max(min(least, kept.size.height), kept.size.height + height)
            )
            let step = CGSize(
                width: sides.x * (size.width - kept.size.width) / 2, height: -sides.y * (size.height - kept.size.height) / 2)
            let moved = inPhoto(step, scale: 1)
            return (size, CGPoint(x: kept.center.x + moved.x, y: kept.center.y + moved.y))
        }
        func fits(_ frame: (size: CGSize, center: CGPoint)) -> Bool {
            let across = frame.size.width * cosine + frame.size.height * sine
            let along = frame.size.width * sine + frame.size.height * cosine
            return across / 2 + abs(frame.center.x) <= whole.width / 2 + 0.01
                && along / 2 + abs(frame.center.y) <= whole.height / 2 + 0.01
        }
        /// How much of the way stays inside the photo.
        func most(_ isInside: (Double) -> Bool) -> Double {
            if isInside(1) { return 1 }
            var (low, high) = (0.0, 1.0)
            for _ in 0..<30 {
                let middle = (low + high) / 2
                if isInside(middle) { low = middle } else { high = middle }
            }
            return low
        }
        // One after the other, so that a corner can slide along an edge.
        let width = growth.width * most { fits(frame(growth.width * $0, 0)) }
        let height = growth.height * most { fits(frame(width, growth.height * $0)) }
        let next = frame(width, height)

        var result = self
        // What placement(in:) takes off a turned frame.
        let trim = angle == 0 ? 0.0 : 3
        result.aspect = (next.size.width + trim) / (next.size.height + trim)
        result.zoom = 1
        result.zoom = max(1, (result.placement(in: whole).size.width + trim) / (next.size.width + trim))
        result.center(on: next.center, in: whole)
        return result
    }

    /// Turns the photo with its frame, so that the same part is kept.
    public mutating func turnWithFrame() {
        turns = (turns + 1) % 4
        aspect = aspect.map { 1 / $0 }
        (x, y) = (y, -x)
    }

    /// A known shape such as "3:2", or else how much longer the long side is, such as "1.43:1".
    public static func ratio(of size: CGSize) -> String {
        let isWide = size.width >= size.height
        let value = Double(max(size.width, size.height)) / Double(max(1, min(size.width, size.height)))
        let known = [(1, 1), (5, 4), (4, 3), (7, 5), (3, 2), (16, 10), (16, 9), (2, 1), (21, 9)]
        if let (long, short) = known.first(where: { abs(value / (Double($0.0) / Double($0.1)) - 1) < 0.005 }) {
            return isWide ? "\(long):\(short)" : "\(short):\(long)"
        }
        let number = value.formatted(.number.precision(.fractionLength(2)))
        return isWide ? "\(number):1" : "1:\(number)"
    }

    private mutating func center(on point: CGPoint, in whole: CGSize) {
        let reach = placement(in: whole).reach
        x = reach.width > 0.5 ? min(1, max(-1, point.x / reach.width)) : 0
        y = reach.height > 0.5 ? min(1, max(-1, point.y / reach.height)) : 0
    }

    private func inPhoto(_ distance: CGSize, scale: Double) -> CGPoint {
        let radians = angle * .pi / 180
        let (right, up) = (distance.width / scale, -distance.height / scale)
        return CGPoint(x: right * cos(radians) - up * sin(radians), y: right * sin(radians) + up * cos(radians))
    }

    public func apply(to photo: CIImage) -> CIImage { cut(oriented(photo)) }

    /// The whole photo, flipped and turned.
    func oriented(_ photo: CIImage) -> CIImage {
        var image = photo
        if isFlipped { image = image.transformed(by: CGAffineTransform(scaleX: -1, y: 1)) }
        if turns % 4 != 0 { image = image.transformed(by: CGAffineTransform(rotationAngle: -.pi / 2 * Double(turns))) }
        return image
    }

    /// The part that is kept, of a photo that is flipped and turned already.
    func cut(_ photo: CIImage) -> CIImage {
        var image = tilted(photo)
        let whole = image.extent
        let radians = angle * .pi / 180
        let kept = placement(in: whole.size)
        let (width, height) = (kept.size.width, kept.size.height)
        let center = CGPoint(x: whole.midX + kept.center.x, y: whole.midY + kept.center.y)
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

    /// A JPEG to share. The pixels themselves are upright, since some apps ignore the note that says how to turn them.
    /// Returns false if the file can't be read.
    public static func writeUpright(_ data: Data, to file: URL, longestSide: Double? = nil, keepsPlace: Bool) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let isUpright = (all[kCGImagePropertyOrientation] as? Int ?? 1) == 1
        let isJPEG = CGImageSourceGetType(source) as String? == UTType.jpeg.identifier
        if isUpright, isJPEG, longestSide == nil {
            if keepsPlace { return (try? data.write(to: file)) != nil }
            // Copies the pixels as they are, so nothing gets worse.
            let changes = [kCGImageMetadataShouldExcludeGPS: true] as CFDictionary
            if let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil),
                CGImageDestinationCopyImageSource(target, source, changes, nil) { return true }
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(longestSide ?? 100_000),
        ]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return false }
        var kept: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: longestSide == nil ? 0.95 : 0.9, kCGImagePropertyOrientation: 1,
        ]
        if var exif = all[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = picture.width
            exif[kCGImagePropertyExifPixelYDimension] = picture.height
            kept[kCGImagePropertyExifDictionary] = exif
        }
        if var tiff = all[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            kept[kCGImagePropertyTIFFDictionary] = tiff
        }
        if keepsPlace { kept[kCGImagePropertyGPSDictionary] = all[kCGImagePropertyGPSDictionary] }
        CGImageDestinationAddImage(target, picture, kept as CFDictionary)
        return CGImageDestinationFinalize(target)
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
