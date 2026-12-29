import Foundation
import Testing

@testable import EditKit

struct AutoColorTests {
    /// All brightnesses from the first to the second, with a color on top.
    private func ramp(_ low: Float, _ high: Float, tint: SIMD3<Float> = .one) -> [SIMD3<Float>] {
        (0..<400).map { tint * (low + (high - low) * Float($0) / 399) }
    }

    private func middle(_ pixels: [SIMD3<Float>]) -> Float { pixels.map { ($0 * SIMD3(0.2126, 0.7152, 0.0722)).sum() }.sorted()[pixels.count / 2] }

    @Test func darkPhotosGetBrighterAndBrightOnesDarker() {
        for (pixels, isDark) in [(ramp(0.02, 0.4), true), (ramp(0.5, 0.99), false)] {
            let edit = ColorEdit().balanced(for: pixels)
            let after = middle(pixels.map(edit.apply))
            #expect((after > middle(pixels)) == isDark)
            #expect(after > 0.15 && after < 0.8)
        }
    }

    @Test func aGoodPhotoStaysAboutTheSame() {
        let pixels = ramp(0.01, 0.95)
        let edit = ColorEdit().balanced(for: pixels)
        #expect(abs(middle(pixels.map(edit.apply)) - middle(pixels)) < 0.06)
        #expect(abs(edit.exposure) < 0.1 && edit.contrast < 0.1)
    }

    @Test func flatPhotosGetMoreContrast() {
        let pixels = ramp(0.35, 0.6)
        let edit = ColorEdit().balanced(for: pixels)
        let after = pixels.map(edit.apply)
        #expect(after.last!.y - after.first!.y > pixels.last!.y - pixels.first!.y + 0.05)
    }

    @Test func warmsAColdPhotoButNotBlackAndWhite() {
        #expect(ColorEdit().balanced(for: ramp(0.1, 0.9, tint: [0.92, 0.97, 1])).warmth > 0.02)
        let gray = ColorEdit().balanced(for: ramp(0.1, 0.9))
        #expect(gray.vibrance == 0 && abs(gray.warmth) < 0.01)
        // The colors of a sunset are the photo.
        #expect(ColorEdit().balanced(for: ramp(0.1, 0.9, tint: [1, 0.6, 0.3])).warmth == 0)
    }

    @Test func keepsCurvesAndStaysInRange() {
        var edit = ColorEdit()
        edit.exposure = 1
        edit.curves.red.move(1, to: Curve.Point(0.8, 1))
        for pixels in [ramp(0, 0), ramp(1, 1), ramp(0, 1), []] {
            let new = edit.balanced(for: pixels)
            #expect(new.curves == edit.curves)
            for value in [new.exposure, new.contrast, new.highlights, new.shadows, new.whites, new.blacks, new.warmth, new.vibrance] {
                #expect(value.isFinite && abs(value) <= 0.6)
            }
        }
    }
}
