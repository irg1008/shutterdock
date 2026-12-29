import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// A 3D LUT: a table that turns every color into another one, as saved in .cube files.
public struct Cube: Equatable, Sendable {
    public enum Problem: LocalizedError {
        case notACube, oneDimensional

        public var errorDescription: String? {
            switch self {
            case .notACube: String(localized: "This file isn't a complete .cube LUT.", bundle: .main)
            case .oneDimensional: String(localized: "This is a 1D LUT, which only changes brightness. ShutterDock needs a 3D one.", bundle: .main)
            }
        }
    }

    public let size: Int
    /// Red changes first, then green, then blue.
    let values: [SIMD3<Float>]
    private var low = SIMD3<Float>.zero
    private var high = SIMD3<Float>.one

    /// Light and color changes, followed by a look, as one table.
    public init(_ color: ColorEdit, look: Cube? = nil, strength: Double = 1) {
        let size = min(64, max(33, look?.size ?? 0))
        self.size = size
        var values: [SIMD3<Float>] = []
        values.reserveCapacity(size * size * size)
        let step = 1 / Float(size - 1)
        let curves = Curves.Tables(color.curves)
        for blue in 0..<size {
            for green in 0..<size {
                for red in 0..<size {
                    var result = color.apply(SIMD3(Float(red), Float(green), Float(blue)) * step)
                    if let curves { result = curves.apply(result) }
                    if let look { result += (look.sample(result) - result) * Float(strength) }
                    values.append(result.clamped(lowerBound: .zero, upperBound: .one))
                }
            }
        }
        self.values = values
    }

    private init(size: Int, _ change: (SIMD3<Float>) -> SIMD3<Float>) {
        self.size = size
        let step = 1 / Float(size - 1)
        values = (0..<size * size * size).map { index in
            change(SIMD3(Float(index % size), Float(index / size % size), Float(index / size / size)) * step)
        }
    }

    /// Violet shadows, green in the middle, then orange and pink lights. Everything stays as bright as it was, so the photo still reads well.
    public static let rainbow = Cube(size: 33) { color in
        let light = (color * SIMD3(0.2126, 0.7152, 0.0722)).sum()
        let turn = 0.85 - 0.95 * min(1, max(0, (light - 0.06) / 0.8))
        let hue = (turn < 0 ? turn + 1 : turn) * 6
        let pure = SIMD3(abs(hue - 3) - 1, 2 - abs(hue - 2), 2 - abs(hue - 4)).clamped(lowerBound: .zero, upperBound: .one)
        let tint = pure - (pure * SIMD3(0.2126, 0.7152, 0.0722)).sum()
        // As colorful as this brightness allows.
        let room = min((1 - light) / max(tint.max(), 0.001), light / max(-tint.min(), 0.001))
        let painted = light + tint * min(0.8, room)
        return (color + (painted - color) * 0.65).clamped(lowerBound: .zero, upperBound: .one)
    }

    public init(text: String) throws {
        var size = 0
        var values: [SIMD3<Float>] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let words = line.split(whereSeparator: \.isWhitespace)
            guard let first = words.first, !first.hasPrefix("#") else { continue }
            let numbers = words.compactMap { Float($0) }
            switch first {
            case "TITLE": continue
            case "LUT_1D_SIZE": throw Problem.oneDimensional
            case "LUT_3D_SIZE":
                size = words.last.flatMap { Int($0) } ?? 0
                guard (2...129).contains(size) else { throw Problem.notACube }
                values.reserveCapacity(size * size * size)
            case "DOMAIN_MIN" where numbers.count == 3: low = SIMD3(numbers[0], numbers[1], numbers[2])
            case "DOMAIN_MAX" where numbers.count == 3: high = SIMD3(numbers[0], numbers[1], numbers[2])
            case _ where numbers.count == 3 && words.count == 3:
                values.append(SIMD3(numbers[0], numbers[1], numbers[2]))
            // Programs add their own lines, which don't matter here.
            default: continue
            }
        }
        guard size > 0, values.count == size * size * size, all(high .> low),
            values.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        else { throw Problem.notACube }
        self.size = size
        self.values = values
    }

    public func text(title: String) -> String {
        let name = title.filter { $0 != "\"" && !$0.isNewline }
        let lines = values.map { String(format: "%.6f %.6f %.6f", $0.x, $0.y, $0.z) }
        return "TITLE \"\(name)\"\nLUT_3D_SIZE \(size)\n" + lines.joined(separator: "\n") + "\n"
    }

    /// The color between the eight nearest entries.
    func sample(_ color: SIMD3<Float>) -> SIMD3<Float> {
        let place = ((color - low) / (high - low)).clamped(lowerBound: .zero, upperBound: .one) * Float(size - 1)
        let start = place.rounded(.down).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: Float(size - 2)))
        let part = place - start
        let (red, green, blue) = (Int(start.x), Int(start.y), Int(start.z))
        func row(_ green: Int, _ blue: Int) -> SIMD3<Float> {
            let index = red + size * (green + size * blue)
            return values[index] + (values[index + 1] - values[index]) * part.x
        }
        let near = row(green, blue) + (row(green + 1, blue) - row(green, blue)) * part.y
        let far = row(green, blue + 1) + (row(green + 1, blue + 1) - row(green, blue + 1)) * part.y
        return near + (far - near) * part.z
    }

    func apply(to image: CIImage) -> CIImage {
        let filter = CIFilter.colorCubeWithColorSpace()
        filter.inputImage = image
        filter.cubeDimension = Float(size)
        filter.cubeData = data
        filter.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        return filter.outputImage ?? image
    }

    /// As Core Image wants it.
    private var data: Data {
        var floats: [Float] = []
        floats.reserveCapacity(values.count * 4)
        for value in values { floats += [value.x, value.y, value.z, 1] }
        return floats.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}
