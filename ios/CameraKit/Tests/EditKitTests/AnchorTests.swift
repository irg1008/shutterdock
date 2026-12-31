import CoreImage
@testable import EditKit
import Foundation
import Testing

@Suite struct AnchorTests {
    private let size = CGSize(width: 600, height: 400)
    private var black: CIImage { CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size)) }

    private func glow(_ x: Double, _ y: Double) -> LensLayer {
        var layer = LensLayer(.glow)
        (layer.strength, layer.size, layer.x, layer.y) = (1, 0.2, x, y)
        return layer
    }

    private func draw(_ edit: PhotoEdit) -> CIImage { edit.apply(to: black, grade: Grade(PhotoEdit(), look: nil)) }

    /// Where the light is, from 0 to 1.
    private func brightest(_ image: CIImage) -> CGPoint {
        let (width, height) = (Int(image.extent.width), Int(image.extent.height))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        CIContext().render(image, toBitmap: &pixels, rowBytes: width * 4, bounds: image.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        var (sum, x, y) = (0.0, 0.0, 0.0)
        for row in 0..<height {
            for column in 0..<width where pixels[(row * width + column) * 4 + 2] > 200 {
                (sum, x, y) = (sum + 1, x + Double(column), y + Double(height - 1 - row))
            }
        }
        return CGPoint(x: x / max(1, sum) / Double(width), y: y / max(1, sum) / Double(height))
    }

    private func close(_ one: CGPoint, _ other: CGPoint, _ limit: Double = 0.03) -> Bool { hypot(one.x - other.x, one.y - other.y) < limit }

    @Test func lightsAreCroppedWithThePhoto() {
        var edit = PhotoEdit()
        edit.lens.layers = [glow(0.4, 0.6)]
        #expect(close(brightest(draw(edit)), CGPoint(x: 0.4, y: 0.6)))
        (edit.crop.zoom, edit.crop.x, edit.crop.y) = (1.6, -0.4, 0.3)
        for angle in [0.0, 12] {
            for tilt in [0.0, 0.6] {
                (edit.crop.angle, edit.crop.vertical, edit.crop.horizontal) = (angle, tilt, -tilt / 2)
                let place = edit.crop.shown(CGPoint(x: 0.4, y: 0.6), in: size)
                let found = brightest(draw(edit))
                #expect(close(found, place), "\(angle) \(tilt): \(found) \(place)")
                #expect(close(edit.crop.onPhoto(place, in: size), CGPoint(x: 0.4, y: 0.6), 0.0001))
            }
        }
    }

    @Test func lightsFollowTurnsAndFlips() {
        var edit = PhotoEdit()
        var layer = glow(0.2, 0.7)
        edit.lens.layers = [layer]
        edit.crop.turns = 1
        #expect(close(brightest(draw(edit)), CGPoint(x: 0.7, y: 0.8)))
        edit.crop.isFlipped = true
        #expect(close(brightest(draw(edit)), CGPoint(x: 0.7, y: 0.2)))
        edit.crop = Crop()
        #expect(close(CGPoint(x: edit.lens.layers[0].x, y: edit.lens.layers[0].y), CGPoint(x: 0.2, y: 0.7), 0.0001))

        layer = LensLayer(.beams)
        layer.turn = 30
        edit.lens.layers = [layer]
        edit.crop.turns = 1
        #expect(abs(edit.lens.layers[0].turn + 60) < 0.001)
        edit.crop.turns = 0
        edit.crop.isFlipped = true
        #expect(abs(edit.lens.layers[0].turn + 30) < 0.001)
    }

    @Test func aLightStaysUnderTheFinger() {
        var crop = Crop()
        (crop.zoom, crop.angle, crop.x, crop.vertical) = (2, 20, 0.5, 0.3)
        var layer = crop.placed(glow(0.5, 0.5), in: size)
        #expect(close(crop.shown(CGPoint(x: layer.x, y: layer.y), in: size), CGPoint(x: 0.5, y: 0.5), 0.0001))
        crop.move(&layer, 0.2, -0.1, in: size)
        #expect(close(crop.shown(CGPoint(x: layer.x, y: layer.y), in: size), CGPoint(x: 0.7, y: 0.4), 0.0001))
    }

    @Test(arguments: LensLayer.Group.edges.kinds) func edgesStayInTheMiddleUntilTheyAreMoved(kind: LensLayer.Kind) throws {
        var crop = Crop()
        (crop.zoom, crop.angle, crop.x) = (2, 10, 0.5)
        var layer = LensLayer(kind)
        #expect(crop.place(of: layer, in: size) == CGPoint(x: 0.5, y: 0.5))
        // Also in edits of versions that couldn't move it, which saved no place of its own.
        let saved = try JSONDecoder().decode(LensLayer.self, from: JSONEncoder().encode(layer))
        #expect(crop.place(of: saved, in: size) == CGPoint(x: 0.5, y: 0.5))
        crop.move(&layer, 0.2, -0.1, in: size)
        #expect(close(crop.place(of: layer, in: size), CGPoint(x: 0.7, y: 0.4), 0.0001))
        #expect(close(crop.place(of: layer.copy(), in: size), CGPoint(x: 0.7, y: 0.4), 0.0001))
        // From then on it's part of the photo, and turns with it.
        var edit = PhotoEdit()
        edit.lens.layers = [LensLayer(kind)]
        edit.crop.move(&edit.lens.layers[0], 0.3, 0, in: size)
        edit.crop.isFlipped = true
        #expect(abs(edit.lens.layers[0].x - 0.2) < 0.001)
    }

    @Test func editsOfEarlierVersionsKeepTheirLightsInPlace() throws {
        var edit = PhotoEdit()
        (edit.crop.zoom, edit.crop.turns) = (2, 1)
        edit.lens.layers = [glow(0.3, 0.8)]
        var saved = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(edit)) as? [String: Any])
        var lens = try #require(saved["lens"] as? [String: Any])
        lens["anchor"] = nil
        saved["lens"] = lens
        var old = try JSONDecoder().decode(PhotoEdit.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(old.needsAnchor)
        old.anchorLights(in: size)
        #expect(close(brightest(draw(old)), CGPoint(x: 0.3, y: 0.8)))
        let again = try JSONDecoder().decode(PhotoEdit.self, from: JSONEncoder().encode(old))
        #expect(!again.needsAnchor && again == old)
    }

    @Test func pastingKeepsLightsWhereTheyShow() {
        var edit = PhotoEdit()
        edit.lens.layers = [glow(0.3, 0.8)]
        var other = PhotoEdit()
        other.crop.turns = 1
        #expect(edit.pasted(onto: other, caption: nil).lens == edit.lens)
    }
}
