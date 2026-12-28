import Foundation

/// Changes to light and color. Each goes from -1 to 1, and 0 changes nothing.
///
/// Every pixel is changed on its own, so that all of it can be saved as a LUT.
public struct ColorEdit: Codable, Equatable, Sendable {
    public var exposure = 0.0
    public var contrast = 0.0
    public var highlights = 0.0
    public var shadows = 0.0
    public var warmth = 0.0
    public var tint = 0.0
    public var saturation = 0.0
    public var vibrance = 0.0

    public init() {}

    func apply(_ color: SIMD3<Float>) -> SIMD3<Float> {
        // Light adds up before the curve that screens expect.
        var light = SIMD3(Self.linear(color.x), Self.linear(color.y), Self.linear(color.z))
        light *= Float(exp2(2 * exposure))
        light *= SIMD3(Float(1 + 0.25 * warmth), Float(1 - 0.15 * tint), Float(1 - 0.25 * warmth))
        var result = SIMD3(Self.curved(light.x), Self.curved(light.y), Self.curved(light.z))

        let luma = min(1, Self.luma(result))
        if luma > 0 {
            let rest = 1 - luma
            let lifted = luma + 0.9 * Float(shadows) * luma * rest * rest * rest
                + 0.9 * Float(highlights) * luma * luma * luma * rest
            result *= lifted / luma
        }
        result = result.clamped(lowerBound: .zero, upperBound: .one)
        result += 0.8 * Float(contrast) * result * (.one - result) * (2 * result - .one)

        let grey = Self.luma(result)
        let high = result.max()
        let colorfulness = high > 0 ? (high - result.min()) / high : 0
        let amount = Float(1 + saturation) * (1 + Float(vibrance) * (1 - colorfulness))
        result = SIMD3(repeating: grey) + (result - SIMD3(repeating: grey)) * amount
        return result.clamped(lowerBound: .zero, upperBound: .one)
    }

    private static func luma(_ color: SIMD3<Float>) -> Float { (color * SIMD3(0.2126, 0.7152, 0.0722)).sum() }
    private static func linear(_ value: Float) -> Float { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
    private static func curved(_ value: Float) -> Float { value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055 }
}
