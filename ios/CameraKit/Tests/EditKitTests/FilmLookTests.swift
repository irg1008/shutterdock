import Testing

@testable import EditKit

struct FilmLookTests {
    @Test(arguments: FilmLook.allCases) func brightnessNeverTurnsAround(_ look: FilmLook) {
        let cube = look.cube
        let grays = (0...40).map { cube.sample(SIMD3(repeating: Float($0) / 40)) }
        for (dark, bright) in zip(grays, grays.dropFirst()) {
            #expect(bright.x >= dark.x - 0.002 && bright.y >= dark.y - 0.002 && bright.z >= dark.z - 0.002)
        }
        // Black stays dark, and white bright.
        #expect(grays[0].max() < 0.16 && grays[40].min() > 0.8)
        #expect(cube != Cube(ColorEdit()))
    }

    @Test(arguments: [FilmLook.newsprint, .silver]) func blackAndWhiteHasNoColor(_ look: FilmLook) {
        for color in [SIMD3<Float>(1, 0, 0), [0, 1, 0], [0.2, 0.4, 1]] {
            let gray = look.cube.sample(color)
            #expect(gray.max() - gray.min() < 0.06)
        }
    }
}
