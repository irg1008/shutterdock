import CoreImage
import Foundation
import Testing

@testable import EditKit

struct EditTests {
    private func isClose(_ one: SIMD3<Float>, _ other: SIMD3<Float>, by limit: Float = 0.01) -> Bool {
        let gap = one - other
        return max(abs(gap.x), abs(gap.y), abs(gap.z)) < limit
    }

    private func change(_ edit: (inout ColorEdit) -> Void) -> ColorEdit {
        var color = ColorEdit()
        edit(&color)
        return color
    }

    @Test func nothingChangesByDefault() {
        let cube = Cube(ColorEdit())
        for color in [SIMD3<Float>(0, 0, 0), [1, 1, 1], [0.2, 0.5, 0.9], [0.99, 0.01, 0.4]] {
            #expect(isClose(cube.sample(color), color))
        }
    }

    @Test func slidersDoWhatTheySay() {
        let grey = SIMD3<Float>(repeating: 0.4)
        #expect(change { $0.exposure = 0.5 }.apply(grey).x > 0.5)
        #expect(change { $0.shadows = 1 }.apply([0.1, 0.1, 0.1]).x > 0.13)
        #expect(change { $0.highlights = -1 }.apply([0.8, 0.8, 0.8]).x < 0.75)
        let warm = change { $0.warmth = 1 }.apply(grey)
        #expect(warm.x > warm.y && warm.y > warm.z)
        let mono = change { $0.saturation = -1 }.apply([0.9, 0.2, 0.1])
        #expect(abs(mono.x - mono.z) < 0.001)
        let hard = change { $0.contrast = 1 }
        #expect(hard.apply([0.25, 0.25, 0.25]).x < 0.25 && hard.apply([0.75, 0.75, 0.75]).x > 0.75)
    }

    /// More light in must never mean less light out, which would show as strange edges.
    @Test(arguments: [-1.0, 1.0]) func slidersKeepTheOrderOfLight(_ amount: Double) {
        for path in [\ColorEdit.exposure, \.contrast, \.highlights, \.shadows] {
            let color = change { $0[keyPath: path] = amount }
            let steps = (0...100).map { color.apply(SIMD3(repeating: Float($0) / 100)).x }
            #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 <= $1 + 0.0001 })
        }
    }

    @Test func looksSurviveSavingAndOpening() throws {
        let cube = Cube(change { $0.warmth = 0.5; $0.contrast = 0.3 })
        let opened = try Cube(text: cube.text(title: "My \"look\"\n"))
        #expect(opened.size == cube.size)
        #expect(isClose(opened.sample([0.3, 0.6, 0.1]), cube.sample([0.3, 0.6, 0.1]), by: 0.0001))
        // Half as strong is half way.
        let half = Cube(ColorEdit(), look: cube, strength: 0.5).sample([0.5, 0.5, 0.5])
        #expect(isClose(half, (cube.sample([0.5, 0.5, 0.5]) + 0.5) / 2))
    }

    @Test func otherProgramsFilesOpen() throws {
        let swap = "# a comment\r\nTITLE \"Swap\"\r\nLUT_3D_SIZE 2\r\nDOMAIN_MIN 0 0 0\r\nDOMAIN_MAX 1 1 1\r\n\r\n"
            + "0 0 0\r\n0 0 1\r\n0 1 0\r\n0 1 1\r\n1 0 0\r\n1 0 1\r\n1 1 0\r\n1 1 1\r\n"
        #expect(isClose(try Cube(text: swap).sample([1, 0.5, 0]), [0, 0.5, 1]))
        #expect(throws: Cube.Problem.self) { try Cube(text: "LUT_3D_SIZE 2\n0 0 0\n") }
        #expect(throws: Cube.Problem.self) { try Cube(text: "LUT_1D_SIZE 2\n0 0 0\n1 1 1\n") }
        #expect(throws: Cube.Problem.self) { try Cube(text: "not a lut") }
    }

    @Test func croppingKeepsTheShapeAndStaysInside() {
        let photo = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 600, height: 400))
        var crop = Crop()
        #expect(crop.apply(to: photo).extent == CGRect(x: 0, y: 0, width: 600, height: 400))
        crop.turns = 1
        #expect(crop.apply(to: photo).extent.size == CGSize(width: 400, height: 600))
        crop.aspect = 1
        #expect(crop.apply(to: photo).extent.size == CGSize(width: 400, height: 400))
        for angle in [-20.0, 7, 20] {
            crop.angle = angle
            crop.zoom = 1.5
            (crop.x, crop.y) = (1, -1)
            let result = crop.apply(to: photo)
            #expect(abs(result.extent.width - result.extent.height) <= 1)
            // Nothing from outside the photo shows, so every corner is still red.
            for corner in [(0, 0), (result.extent.width - 1, 0), (0, result.extent.height - 1)] {
                #expect(pixel(of: result, at: CGPoint(x: corner.0, y: corner.1)).x > 0.9)
            }
        }
    }

    @Test func thePhotoMatchesTheTable() {
        var edit = PhotoEdit()
        edit.color.warmth = 0.8
        edit.color.exposure = 0.2
        let cube = Cube(edit.color)
        let photo = CIImage(color: CIColor(red: 0.5, green: 0.4, blue: 0.3, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!)
            .cropped(to: CGRect(x: 0, y: 0, width: 20, height: 20))
        let result = pixel(of: edit.apply(to: photo, cube: cube), at: CGPoint(x: 10, y: 10))
        #expect(isClose(result, cube.sample([0.5, 0.4, 0.3]), by: 0.02))
        edit.sharpness = 1
        edit.vignette = 1
        #expect(edit.apply(to: photo, cube: cube).extent == photo.extent)
    }

    @Test func editsCanBeOpenedAgain() throws {
        var edit = PhotoEdit()
        edit.look = "Mono"
        edit.crop.aspect = 0.8
        #expect(try JSONDecoder().decode(PhotoEdit.self, from: JSONEncoder().encode(edit)) == edit)
    }

    private func pixel(of image: CIImage, at point: CGPoint) -> SIMD3<Float> {
        var bytes = [UInt8](repeating: 0, count: 4)
        CIContext().render(
            image, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(origin: point, size: CGSize(width: 1, height: 1)),
            format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )
        return SIMD3(Float(bytes[0]), Float(bytes[1]), Float(bytes[2])) / 255
    }
}
