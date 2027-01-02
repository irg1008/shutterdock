import CoreImage
import Foundation

/// A histogram: how much of a photo is how bright in each color, from black on the left to white. Each list goes from 0 to 1.
public struct Tones: Equatable, Sendable {
    public let red: [Double]
    public let green: [Double]
    public let blue: [Double]

    public init?(of photo: CIImage, with context: CIContext) {
        let pixels = photo.pixels(longestSide: 200, with: context)
        guard !pixels.isEmpty else { return nil }
        self.init(pixels)
    }

    init(_ pixels: [SIMD3<Float>], parts: Int = 64) {
        var counts = [[Double]](repeating: [Double](repeating: 0, count: parts), count: 3)
        for pixel in pixels {
            for color in 0..<3 { counts[color][min(parts - 1, max(0, Int(pixel[color] * Float(parts))))] += 1 }
        }
        let soft = counts.map(Self.softened)
        // As high as there is room, and the same for all, so that the colors can be compared.
        // Pure black and white don't count for it, since a burnt-out sky would flatten all the rest.
        let inner = soft.flatMap { $0.dropFirst(2).dropLast(2) }.max() ?? 0
        let highest = inner > 0 ? inner : soft.joined().max() ?? 0
        let lists = highest > 0 ? soft.map { $0.map { min(1, $0 / highest) } } : soft
        (red, green, blue) = (lists[0], lists[1], lists[2])
    }

    private static func softened(_ counts: [Double]) -> [Double] {
        counts.indices.map { index in
            (counts[max(0, index - 1)] + 2 * counts[index] + counts[min(counts.count - 1, index + 1)]) / 4
        }
    }
}

extension CIImage {
    /// The colors of a small version, from 0 to 1.
    func pixels(longestSide: Double, with context: CIContext) -> [SIMD3<Float>] {
        let small = fitted(to: longestSide)
        let frame = small.extent.integral
        let (width, height) = (Int(frame.width), Int(frame.height))
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        var numbers = [Float](repeating: 0, count: width * height * 4)
        numbers.withUnsafeMutableBytes {
            context.render(small, toBitmap: $0.baseAddress!, rowBytes: width * 16, bounds: frame, format: .RGBAf, colorSpace: space)
        }
        return stride(from: 0, to: numbers.count, by: 4).map {
            SIMD3(numbers[$0], numbers[$0 + 1], numbers[$0 + 2]).clamped(lowerBound: .zero, upperBound: .one)
        }
    }
}
