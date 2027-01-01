import Testing

@testable import EditKit

struct TonesTests {
    private func gray(_ value: Float, _ count: Int = 100) -> [SIMD3<Float>] { Array(repeating: SIMD3(repeating: value), count: count) }
    private func peak(_ list: [Double]) -> Int { list.firstIndex(of: list.max()!)! }

    @Test func darkIsOnTheLeftAndBrightOnTheRight() {
        #expect(peak(Tones(gray(0.1), after: ColorEdit()).light) == 6)
        #expect(peak(Tones(gray(0.9), after: ColorEdit()).light) == 57)
    }

    @Test func theLightCurveMovesOnlyTheColors() {
        var color = ColorEdit()
        color.curves.all = Curve((0, 0), (0.5, 0.8), (1, 1))
        let tones = Tones(gray(0.5), after: color)
        #expect(peak(tones.light) == 32)
        #expect(peak(tones.red) > 48)
        // A color's own curve doesn't move what it gets.
        color.curves.red = Curve((0, 0), (0.5, 0.2), (1, 1))
        #expect(Tones(gray(0.5), after: color) == tones)
    }

    @Test func slidersMoveIt() {
        var color = ColorEdit()
        color.exposure = 0.5
        #expect(peak(Tones(gray(0.4), after: color).light) > peak(Tones(gray(0.4), after: ColorEdit()).light))
    }

    @Test func aBurntOutSkyDoesNotFlattenTheRest() {
        let tones = Tones(gray(1, 10000) + gray(0.4, 100), after: ColorEdit())
        #expect(tones.light[25] == 1)
        #expect(tones.light.allSatisfy { (0...1).contains($0) })
    }
}
