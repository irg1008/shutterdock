import CoreImage
import Foundation

extension ColorEdit {
    /// Balances the light and the color of a photo, the way a careful hand would: a little, and never more than it needs.
    /// The curves stay as they are.
    public func balanced(for photo: CIImage, with context: CIContext) -> ColorEdit {
        let small = photo.fitted(to: 160)
        let frame = small.extent.integral
        let (width, height) = (Int(frame.width), Int(frame.height))
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return self }
        var numbers = [Float](repeating: 0, count: width * height * 4)
        numbers.withUnsafeMutableBytes {
            context.render(small, toBitmap: $0.baseAddress!, rowBytes: width * 16, bounds: frame, format: .RGBAf, colorSpace: space)
        }
        let pixels = stride(from: 0, to: numbers.count, by: 4).map {
            SIMD3(numbers[$0], numbers[$0 + 1], numbers[$0 + 2]).clamped(lowerBound: .zero, upperBound: .one)
        }
        return balanced(for: pixels)
    }

    func balanced(for pixels: [SIMD3<Float>]) -> ColorEdit {
        var edit = ColorEdit()
        edit.curves = curves
        guard !pixels.isEmpty else { return edit }

        func brightness(_ share: Double, after edit: ColorEdit) -> Double {
            let lumas = pixels.map { Double((edit.apply($0) * SIMD3(0.2126, 0.7152, 0.0722)).sum()) }.sorted()
            return lumas[min(lumas.count - 1, Int(share * Double(lumas.count)))]
        }
        func limited(_ value: Double, _ low: Double, _ high: Double) -> Double { min(high, max(low, value)) }
        func light(_ value: Double) -> Double { pow(max(0.02, value), 2.2) }

        // Warmth first, from what should be gray. A sunset has little of that, and keeps its colors.
        let grays = pixels.filter { $0.max() > 0.2 && $0.max() < 0.95 && $0.max() - $0.min() < 0.15 * $0.max() }
        if grays.count * 8 > pixels.count {
            let sum = grays.reduce(SIMD3<Float>.zero, +) / Float(grays.count)
            let (red, blue) = (light(Double(sum.x)), light(Double(sum.z)))
            edit.warmth = limited(2 * (blue - red) / (blue + red), -0.2, 0.2)
        }

        // Halfway to a middle brightness, so that a night stays a night. Bright parts must not burn out.
        let wanted = log2(light(0.46) / light(brightness(0.5, after: edit))) / 2
        let room = log2(1.15 / light(brightness(0.98, after: edit))) / 2
        edit.exposure = limited(min(wanted * 0.5, max(0, room)), -0.25, 0.4)

        let (dark, bright) = (brightness(0.1, after: edit), brightness(0.95, after: edit))
        edit.shadows = limited((0.14 - dark) * 3, 0, 0.35)
        edit.highlights = limited((0.9 - bright) * 3, -0.3, 0)
        edit.blacks = limited((0.03 - brightness(0.01, after: edit)) * 5, -0.6, 0)
        edit.whites = limited((0.93 - brightness(0.99, after: edit)) * 3, 0, 0.6)
        let spread = brightness(0.9, after: edit) - brightness(0.1, after: edit)
        edit.contrast = limited((0.62 - spread) * 1.2, 0, 0.45)

        let colorfulness = pixels.reduce(0) { $0 + Double($1.max() > 0 ? ($1.max() - $1.min()) / $1.max() : 0) } / Double(pixels.count)
        // A black and white photo has nothing to bring out.
        if colorfulness > 0.03 { edit.vibrance = limited((0.5 - colorfulness) * 0.6, 0, 0.2) }
        return edit
    }
}
