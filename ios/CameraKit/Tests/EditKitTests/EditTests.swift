import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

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
        // The ends move, and the middle hardly does.
        #expect(change { $0.blacks = 1 }.apply([0, 0, 0]).x > 0.1 && change { $0.blacks = 1 }.apply([0.5, 0.5, 0.5]).x < 0.51)
        #expect(change { $0.whites = -1 }.apply([1, 1, 1]).x < 0.9 && change { $0.whites = -1 }.apply([0.5, 0.5, 0.5]).x > 0.49)
        let warm = change { $0.warmth = 1 }.apply(grey)
        #expect(warm.x > warm.y && warm.y > warm.z)
        let mono = change { $0.saturation = -1 }.apply([0.9, 0.2, 0.1])
        #expect(abs(mono.x - mono.z) < 0.001)
        let hard = change { $0.contrast = 1 }
        #expect(hard.apply([0.25, 0.25, 0.25]).x < 0.25 && hard.apply([0.75, 0.75, 0.75]).x > 0.75)
    }

    /// More light in must never mean less light out, which would show as strange edges.
    @Test(arguments: [-1.0, 1.0]) func slidersKeepTheOrderOfLight(_ amount: Double) {
        for path in [\ColorEdit.exposure, \.contrast, \.highlights, \.shadows, \.whites, \.blacks] {
            let color = change { $0[keyPath: path] = amount }
            let steps = (0...100).map { color.apply(SIMD3(repeating: Float($0) / 100)).x }
            #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 <= $1 + 0.0001 })
        }
    }

    @Test func curvesGoThroughTheirPoints() throws {
        var curve = Curve()
        #expect(abs(curve.value(at: 0.3) - 0.3) < 0.001)
        let first = curve.add(at: 0.25)
        let dark = try #require(first)
        curve.move(dark, to: .init(0.25, 0.1))
        let second = curve.add(at: 0.75)
        let bright = try #require(second)
        curve.move(bright, to: .init(0.75, 0.9))
        #expect(abs(curve.value(at: 0.25) - 0.1) < 0.001 && abs(curve.value(at: 0.75) - 0.9) < 0.001)
        // Points that rise make a line that only rises.
        let line = curve.values(at: (0...200).map { Double($0) / 200 })
        #expect(zip(line, line.dropFirst()).allSatisfy { $0 <= $1 + 0.0001 })
        // Points can't pass each other, and the ends stay.
        curve.move(dark, to: .init(0.9, 0.5))
        #expect(curve.points[dark].x < curve.points[bright].x)
        curve.remove(0)
        #expect(curve.points.count == 4)
        let tooClose = curve.add(at: curve.points[bright].x + 0.001)
        #expect(tooClose == nil)
    }

    @Test func curvesBecomePartOfTheLook() throws {
        var color = ColorEdit()
        color.curves.blue.move(0, to: .init(0, 0.3))
        color.curves.all.move(1, to: .init(1, 0.8))
        let cube = Cube(color)
        #expect(isClose(cube.sample([0, 0, 0]), [0, 0, 0.3]))
        #expect(isClose(cube.sample([1, 1, 1]), [0.8, 0.8, 0.86], by: 0.02))
    }

    /// Photos edited before curves, whites, blacks and clarity came must keep their edits.
    @Test func olderEditsStillOpen() throws {
        let old = #"{"color":{"exposure":0.4,"contrast":0,"highlights":0,"shadows":0,"warmth":0.2,"tint":0,"saturation":0,"vibrance":0},"strength":1,"sharpness":0.5}"#
        let edit = try JSONDecoder().decode(PhotoEdit.self, from: Data(old.utf8))
        #expect(edit.color.exposure == 0.4 && edit.color.warmth == 0.2 && edit.sharpness == 0.5)
        #expect(edit.color.curves == Curves() && edit.clarity == 0)
        var new = edit
        _ = new.color.curves.red.add(at: 0.5)
        new.clarity = -0.4
        #expect(try JSONDecoder().decode(PhotoEdit.self, from: JSONEncoder().encode(new)) == new)
    }

    @Test func pastingKeepsThePhotosOwnCrop() {
        var one = PhotoEdit(), other = PhotoEdit()
        one.color.exposure = 0.3
        one.crop.angle = 5
        one.frame.color = .white
        one.frame.caption = .init(title: "X30", line: "")
        other.crop.aspect = 1
        let pasted = one.pasted(onto: other, caption: nil)
        #expect(pasted.color == one.color && pasted.crop == other.crop)
        #expect(pasted.frame.color == .white && pasted.frame.caption == nil)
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

    @Test func theRainbowGoesFromDarkToLight() {
        func color(_ light: Float) -> SIMD3<Float> { Cube.rainbow.sample(SIMD3(repeating: light)) }
        #expect(isClose(color(0), .zero, by: 0.001) && isClose(color(1), .one, by: 0.001))
        #expect(color(0.15).max() == color(0.15).z)
        #expect(color(0.5).max() == color(0.5).y)
        #expect(color(0.85).max() == color(0.85).x)
    }

    @Test func aBlackAndWhiteLookTakesTheColorOutOfEffects() throws {
        let grey = CIImage(color: CIColor(red: 0.3, green: 0.3, blue: 0.3)).cropped(to: CGRect(x: 0, y: 0, width: 90, height: 60))
        var edit = PhotoEdit()
        edit.effects.leak = 1
        var layer = LensLayer(.flare)
        (layer.strength, layer.tint) = (1, [1, 0.2, 0.1])
        edit.lens.layers = [layer]
        let mono = Cube(change { $0.saturation = -1 })
        /// How far apart the colors of any pixel are.
        func color(_ look: Cube?) throws -> Int {
            let result = edit.apply(to: grey, grade: Grade(edit, look: look))
            var pixels = [UInt8](repeating: 0, count: 90 * 60 * 4)
            CIContext().render(result, toBitmap: &pixels, rowBytes: 90 * 4, bounds: result.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return stride(from: 0, to: pixels.count, by: 4).map { Int(pixels[$0..<($0 + 3)].max()!) - Int(pixels[$0..<($0 + 3)].min()!) }.max()!
        }
        #expect(try color(nil) > 40)
        #expect(try color(mono) < 5)
    }

    @Test func otherProgramsFilesOpen() throws {
        let swap = "# a comment\r\nTITLE \"Swap\"\r\nLUT_3D_SIZE 2\r\nDOMAIN_MIN 0 0 0\r\nDOMAIN_MAX 1 1 1\r\n\r\n"
            + "0 0 0\r\n0 0 1\r\n0 1 0\r\n0 1 1\r\n1 0 0\r\n1 0 1\r\n1 1 0\r\n1 1 1\r\n"
        #expect(isClose(try Cube(text: swap).sample([1, 0.5, 0]), [0, 0.5, 1]))
        #expect(throws: Cube.Problem.self) { try Cube(text: "LUT_3D_SIZE 2\n0 0 0\n") }
        #expect(throws: Cube.Problem.self) { try Cube(text: "LUT_1D_SIZE 2\n0 0 0\n1 1 1\n") }
        #expect(throws: Cube.Problem.self) { try Cube(text: "not a lut") }
    }

    /// Sliders must feel instant, so no single change may be slow to draw.
    @Test func everyChangeDrawsFast() throws {
        let context = CIContext()
        let noise = try #require(CIFilter.randomGenerator().outputImage).cropped(to: CGRect(x: 0, y: 0, width: 2200, height: 1467))
        let photo = CIImage(cgImage: try #require(context.createCGImage(noise, from: noise.extent)))
        let grade = Grade(PhotoEdit(), look: Cube(ColorEdit()))
        let changes: [(String, (inout PhotoEdit) -> Void)] = [
            ("nothing", { _ in }), ("tilt", { $0.crop.vertical = 0.9 }), ("angle", { $0.crop.angle = 8 }), ("square", { $0.crop.aspect = 1 }),
            ("clarity", { $0.clarity = 0.6 }), ("no clarity", { $0.clarity = -0.6 }),
            ("sharpness", { $0.sharpness = 0.5 }), ("dark vignette", { $0.vignette = 0.9 }), ("white vignette", { $0.vignette = -0.9 }),
            ("leak", { $0.effects.leak = 0.6 }), ("haze", { $0.effects.haze = 0.6 }), ("no haze", { $0.effects.haze = -0.6 }),
            ("glow", { $0.effects.glow = 0.6 }), ("halation", { $0.effects.halation = 0.6 }), ("grain", { $0.effects.grain = 0.6 }),
            ("ten lens layers", { $0.lens = Self.lens([.swirl, .softEdges, .rays, .rays, .streaks, .cross, .flare, .prism, .fog, .bokeh], 0.6) }),
            ("leak, vignette, tilt", { ($0.effects.leak, $0.vignette, $0.crop.vertical) = (0.6, -0.9, 0.9) }),
        ]
        let lens = LensLayer.Kind.allCases.map { kind in (kind.rawValue, { (edit: inout PhotoEdit) in edit.lens = Self.lens([kind], 0.6) }) }
        for (name, change) in changes + lens {
            var edit = PhotoEdit()
            change(&edit)
            var times: [Duration] = []
            for _ in 0..<3 {
                times.append(try ContinuousClock().measure {
                    let result = edit.apply(to: photo, grade: grade)
                    let drawn = try #require(context.createCGImage(result, from: result.extent))
                    // Makes sure that it is really drawn.
                    #expect(drawn.dataProvider?.data != nil)
                })
            }
            print("time: \(name) \(times.map { $0.formatted(.units(allowed: [.milliseconds])) })")
            #expect(times.min()! < .seconds(1), "\(name)")
        }
    }

    /// The camera was held on its side: 60 by 40 pixels with a note to turn them, and red where the top belongs.
    @Test(arguments: [nil, 30.0], [false, true]) func sharedPhotosAreUpright(longestSide: Double?, keepsPlace: Bool) throws {
        let red = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 30, height: 40))
        let photo = red.composited(over: CIImage(color: .blue)).cropped(to: CGRect(x: 0, y: 0, width: 60, height: 40))
        let context = CIContext()
        let pixels = try #require(context.createCGImage(photo, from: photo.extent))
        let sideways = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(sideways, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, pixels, [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:05:01 10:00:00"],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 10.0, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 20.0, kCGImagePropertyGPSLongitudeRef: "E",
            ],
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(target))

        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(PhotoFile.writeUpright(sideways as Data, to: file, longestSide: longestSide, keepsPlace: keepsPlace))
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        let details = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(details[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
        #expect(details[kCGImagePropertyPixelWidth] as? Int == (longestSide == nil ? 40 : 20))
        #expect(details[kCGImagePropertyPixelHeight] as? Int == (longestSide == nil ? 60 : 30))
        let exif = details[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "2026:05:01 10:00:00")
        #expect((details[kCGImagePropertyGPSDictionary] != nil) == keepsPlace)
        // Turned a quarter to the right, the left side is on top.
        let shared = CIImage(cgImage: try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)))
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(
            shared, toBitmap: &pixel, rowBytes: 4,
            bounds: CGRect(x: shared.extent.midX.rounded(.down), y: (shared.extent.maxY - 5).rounded(.down), width: 1, height: 1),
            format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )
        #expect(pixel[0] > 200 && pixel[2] < 60)
    }

    @Test(arguments: [0.0, 12, -20]) func thePhotoFollowsTheFingers(angle: Double) {
        let whole = CGSize(width: 1200, height: 800)
        let shownWidth = 300.0
        /// Where a point of the photo is on the screen, from the middle of the frame.
        func onScreen(_ point: CGPoint, _ crop: Crop) -> CGPoint {
            let kept = crop.placement(in: whole)
            let (scale, turn) = (shownWidth / kept.size.width, -crop.angle * .pi / 180)
            let (right, up) = ((point.x - kept.center.x) * scale, (point.y - kept.center.y) * scale)
            return CGPoint(x: right * cos(turn) - up * sin(turn), y: -(right * sin(turn) + up * cos(turn)))
        }
        var crop = Crop()
        (crop.angle, crop.zoom, crop.x, crop.y) = (angle, 2.5, 0.1, -0.2)
        let point = CGPoint(x: 90, y: -40)
        let start = onScreen(point, crop)
        crop.move(by: CGSize(width: 25, height: -10), in: whole, shownWidth: shownWidth)
        let moved = onScreen(point, crop)
        #expect(abs(moved.x - start.x - 25) < 0.01 && abs(moved.y - start.y + 10) < 0.01)

        crop.zoom(by: 1.3, at: CGSize(width: moved.x, height: moved.y), in: whole, shownWidth: shownWidth)
        let zoomed = onScreen(point, crop)
        #expect(abs(crop.zoom - 3.25) < 0.001)
        #expect(abs(zoomed.x - moved.x) < 0.01 && abs(zoomed.y - moved.y) < 0.01)

        // A long drag stops at the edge.
        crop.move(by: CGSize(width: 90_000, height: 90_000), in: whole, shownWidth: shownWidth)
        #expect(abs(crop.x) <= 1 && abs(crop.y) <= 1)
        crop.zoom(by: 0.001, at: .zero, in: whole, shownWidth: shownWidth)
        #expect(crop.zoom == 1)
    }

    @Test(arguments: [0.0, 12, -20]) func draggingAnEdgeLeavesTheOthers(angle: Double) {
        let whole = CGSize(width: 1200, height: 800)
        var start = Crop()
        (start.angle, start.zoom, start.x, start.y) = (angle, 2, 0.3, -0.2)
        let before = start.placement(in: whole)
        let shownWidth = 300.0
        let scale = shownWidth / before.size.width
        /// A corner of the frame, in the photo.
        func corner(_ kept: Crop.Placement, _ x: Double, _ y: Double) -> SIMD2<Double> {
            let (right, up, turn) = (x * kept.size.width / 2, y * kept.size.height / 2, angle * .pi / 180)
            return SIMD2(kept.center.x + right * cos(turn) - up * sin(turn), kept.center.y + right * sin(turn) + up * cos(turn))
        }
        for (x, y) in [(1.0, 0.0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, 1), (1, -1), (-1, -1)] {
            // Inwards, so there is room, and then far out, where the photo ends.
            for reach in [-40.0, 9000] {
                let result = start.resized(.init(x: x, y: y), by: CGSize(width: x * reach, height: -y * reach), in: whole, shownWidth: shownWidth)
                let after = result.placement(in: whole)
                // The corner across from the finger.
                let (fixedX, fixedY) = (x == 0 ? 1 : -x, y == 0 ? 1 : -y)
                let moved = corner(after, fixedX, fixedY) - corner(before, fixedX, fixedY)
                #expect(abs(moved.x) < 0.6 && abs(moved.y) < 0.6)
                if reach < 0 {
                    #expect(abs(after.size.width - before.size.width - (x == 0 ? 0 : reach / scale)) < 0.1)
                    #expect(abs(after.size.height - before.size.height - (y == 0 ? 0 : reach / scale)) < 0.1)
                } else {
                    #expect(after.size.width * after.size.height > before.size.width * before.size.height)
                }
                for (a, b) in [(1.0, 1.0), (1, -1), (-1, 1), (-1, -1)] {
                    let place = corner(after, a, b)
                    #expect(abs(place.x) < 600.6 && abs(place.y) < 400.6)
                }
            }
        }
        // It can't be closed.
        let closed = start.resized(.init(x: 1, y: 1), by: CGSize(width: -9000, height: 9000), in: whole, shownWidth: shownWidth)
        #expect(closed.placement(in: whole).size.width > 50 && closed.placement(in: whole).size.height > 50)
    }

    @Test func turningAFreeCropKeepsTheSamePart() {
        let whole = CGSize(width: 1200, height: 800)
        var crop = Crop()
        (crop.aspect, crop.zoom, crop.x, crop.y, crop.angle) = (2.2, 1.7, 0.4, 0.6, 5)
        let before = crop.placement(in: whole)
        crop.turnWithFrame()
        let after = crop.placement(in: CGSize(width: 800, height: 1200))
        #expect(abs(after.size.width - before.size.height) < 0.01 && abs(after.size.height - before.size.width) < 0.01)
        #expect(abs(after.center.x - before.center.y) < 0.01 && abs(after.center.y + before.center.x) < 0.01)
    }

    @Test func ratiosHaveTheirUsualNames() {
        #expect(Crop.ratio(of: CGSize(width: 6000, height: 4000)) == "3:2")
        #expect(Crop.ratio(of: CGSize(width: 1080, height: 1350)) == "4:5")
        #expect(Crop.ratio(of: CGSize(width: 501, height: 500)) == "1:1")
        let odd = 1.43.formatted(.number.precision(.fractionLength(2)))
        #expect(Crop.ratio(of: CGSize(width: 1430, height: 1000)) == "\(odd):1")
        #expect(Crop.ratio(of: CGSize(width: 1000, height: 1430)) == "1:\(odd)")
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

    @Test func tiltingCoversTheFrame() {
        let frame = CGRect(x: 0, y: 0, width: 600, height: 400)
        let photo = CIImage(color: .red).cropped(to: frame)
        for (vertical, horizontal) in [(1.0, 0.0), (-1, 0), (0, 1), (0.6, -0.8), (-1, -1)] {
            var crop = Crop()
            (crop.vertical, crop.horizontal) = (vertical, horizontal)
            let result = crop.apply(to: photo)
            #expect(result.extent == frame)
            for corner in [(1, 1), (598, 1), (1, 398), (598, 398)] {
                #expect(pixel(of: result, at: CGPoint(x: corner.0, y: corner.1)).x > 0.9)
            }
        }
        // A square in the middle gets wider at the top.
        var crop = Crop()
        crop.vertical = 1
        let square = CIImage(color: .red).cropped(to: CGRect(x: 200, y: 100, width: 200, height: 200))
            .composited(over: CIImage(color: .black).cropped(to: frame))
        let result = crop.apply(to: square)
        func width(at y: Double) -> Int {
            stride(from: 0.0, to: 600, by: 2).filter { pixel(of: result, at: CGPoint(x: $0, y: y)).x > 0.5 }.count
        }
        #expect(width(at: 240) > width(at: 160) + 5)
    }

    @Test func vignettesGoBothWays() {
        let frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        let photo = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: frame)
        func light(_ amount: Double, _ x: Double, _ y: Double) -> Float {
            var edit = PhotoEdit()
            edit.vignette = amount
            let result = edit.apply(to: photo, grade: Grade(PhotoEdit(), look: nil))
            #expect(result.extent == frame)
            return pixel(of: result, at: CGPoint(x: x, y: y)).x
        }
        let plain = light(0, 2, 2)
        #expect(light(1, 2, 2) < plain - 0.1)
        #expect(light(-1, 2, 2) > 0.9)
        #expect(light(-0.5, 2, 2) > plain + 0.1 && light(-0.5, 2, 2) < light(-1, 2, 2))
        for amount in [-1.0, 1] { #expect(abs(light(amount, 150, 100) - plain) < 0.03) }
    }

    @Test func framesAddAndNeverCut() {
        let photo = CIImage(color: .red).cropped(to: CGRect(x: 10, y: 20, width: 600, height: 400))
        var frame = Frame()
        #expect(frame.apply(to: photo).extent == photo.extent)
        frame.color = .white
        frame.caption = Frame.Caption(title: "Fujifilm X30", line: "1/250 s   f/4   ISO 200   28 mm")
        for aspect in [nil, 4.0 / 5, 1, 9.0 / 16, 16.0 / 9] {
            frame.aspect = aspect
            let result = frame.apply(to: photo)
            let size = result.extent
            #expect(size.origin == .zero && size.width >= 650 && size.height >= 450)
            if let aspect { #expect(abs(size.width / size.height - aspect) < 0.01) }
            // All of the photo is there, and the border is white.
            let reds = stride(from: 0, to: size.width, by: 4).filter {
                let color = pixel(of: result, at: CGPoint(x: $0, y: size.midY + 20))
                return color.x > 0.9 && color.y < 0.1
            }
            #expect(abs(reds.count * 4 - 600) <= 4)
            #expect(pixel(of: result, at: CGPoint(x: 2, y: 2)).y > 0.95)
        }
        // The text makes room for itself, also when it's wider than the photo.
        frame.aspect = nil
        let with = frame.apply(to: photo).extent.height
        frame.caption = nil
        #expect(with > frame.apply(to: photo).extent.height + 20)
        frame.caption = Frame.Caption(title: "", line: String(repeating: "wide ", count: 60))
        #expect(frame.apply(to: photo).extent.width == 650)
    }

    @Test func thePhotoMatchesTheTable() {
        var edit = PhotoEdit()
        edit.color.warmth = 0.8
        edit.color.exposure = 0.2
        let cube = Cube(edit.color)
        let grade = Grade(edit, look: nil)
        let photo = CIImage(color: CIColor(red: 0.5, green: 0.4, blue: 0.3, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!)
            .cropped(to: CGRect(x: 0, y: 0, width: 20, height: 20))
        let result = pixel(of: edit.apply(to: photo, grade: grade), at: CGPoint(x: 10, y: 10))
        #expect(isClose(result, cube.sample([0.5, 0.4, 0.3]), by: 0.02))
        edit.sharpness = 1
        edit.vignette = 1
        #expect(edit.apply(to: photo, grade: grade).extent == photo.extent)
    }

    @Test func effectsChangeLightTheRightWay() {
        let grey = CIImage(color: CIColor(red: 0.3, green: 0.3, blue: 0.3)).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 200))
        func average(_ change: (inout PhotoEdit) -> Void) -> SIMD3<Float> {
            var edit = PhotoEdit()
            change(&edit)
            let result = edit.apply(to: grey, grade: Grade(PhotoEdit(), look: nil))
            #expect(result.extent == grey.extent)
            let filter = CIFilter(name: "CIAreaAverage", parameters: [
                kCIInputImageKey: result, kCIInputExtentKey: CIVector(cgRect: result.extent),
            ])!
            return pixel(of: filter.outputImage!, at: .zero)
        }
        let before = average { _ in }
        #expect(average { $0.effects.haze = 1 }.x > before.x + 0.1)
        let leak = average { $0.effects.leak = 1 }
        #expect(leak.x > before.x + 0.02 && leak.x > leak.z)
        // Grain changes single pixels, not how bright the photo is.
        #expect(isClose(average { $0.effects.grain = 1 }, before, by: 0.04))
        // Without bright lights there is nothing to glow red.
        #expect(isClose(average { $0.effects.halation = 1 }, before, by: 0.01))
        _ = average { $0.effects.haze = -1; $0.effects.glow = 1 }
    }

    /// A wood with small lights in front of a bright sky, in any size.
    private func wood(_ size: CGSize) throws -> CIImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.scaleBy(x: size.width / 300, y: size.height / 200)
        for y in 0..<200 {
            let light = Double(y) / 200
            context.setFillColor(red: 0.15 + 0.8 * light, green: 0.2 + 0.6 * light, blue: 0.3 + 0.35 * light, alpha: 1)
            context.fill(CGRect(x: 0, y: y, width: 300, height: 1))
        }
        context.setFillColor(red: 0.06, green: 0.08, blue: 0.07, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 300, height: 45))
        for tree in 0..<22 { context.fill(CGRect(x: tree * 14 + tree * 37 % 9, y: 30, width: 3 + tree * 5 % 6, height: 170)) }
        for lamp in 0..<14 {
            context.setFillColor(red: 1, green: 0.95, blue: 0.8, alpha: 1)
            context.fillEllipse(in: CGRect(x: 10 + lamp * 21, y: 12 + lamp * 17 % 40, width: 3, height: 3))
        }
        return CIImage(cgImage: try #require(context.makeImage()))
    }

    /// Saving works on every pixel of the photo, unlike the editor's preview.
    @Test func largePhotosSaveFast() throws {
        let photo = try wood(CGSize(width: 6000, height: 4000))
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: file) }
        let context = CIContext()
        func time(_ name: String, _ change: (inout Lens) -> Void) throws {
            let result = through(photo, change)
            let time = try ContinuousClock().measure { try PhotoFile.write(result, like: photo, to: file, with: context) }
            print("time: save \(name) \(time.formatted(.units(allowed: [.milliseconds])))")
            #expect(time < .seconds(5), "\(name)")
        }
        try time("nothing") { _ in }
        for kind in LensLayer.Kind.allCases { try time(kind.rawValue) { $0 = Self.lens([kind], 0.8) } }
        for kinds: [LensLayer.Kind] in [
            [.swirl, .softEdges], [.softEdges, .flare], [.swirl, .flare], [.rays, .rays], [.streaks, .cross], [.flare, .prism, .fog, .bokeh],
            [.rays, .rays, .streaks, .cross, .flare, .prism, .fog, .bokeh], [.swirl, .softEdges, .rays], [.swirl, .softEdges, .rays],
        ] { try time(kinds.map(\.rawValue).joined(separator: "+")) { $0 = Self.lens(kinds, 0.8) } }
        try time("ten lens layers") {
            $0 = Self.lens([.swirl, .softEdges, .rays, .rays, .streaks, .cross, .flare, .prism, .fog, .bokeh], 0.8)
        }
    }

    /// Pictures to look at after a change, since numbers can't tell whether an effect is beautiful.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["EDIT_PICTURES"] != nil)) func drawPictures() throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["EDIT_PICTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let photo = try wood(CGSize(width: 1500, height: 1000))
        func draw(_ name: String, _ change: (inout Lens) -> Void) throws {
            try PhotoFile.write(through(photo, change), like: photo, to: folder.appending(path: "lens-\(name).jpg"), with: CIContext())
        }
        for kind in LensLayer.Kind.allCases { try draw(kind.rawValue) { $0 = Self.lens([kind], 1) } }
        try draw("several") {
            $0 = Self.lens([.beams, .cinema, .bokeh], 0.8)
            ($0.layers[0].x, $0.layers[0].y, $0.layers[0].tint) = (-0.2, 1.2, [1, 0.5, 0.15])
            $0.layers[2].tint = [0.2, 0.9, 0.85]
        }
        try draw("rays-outside") {
            $0 = Self.lens([.rays], 1)
            ($0.layers[0].x, $0.layers[0].y) = (1.3, 1.3)
        }
    }

    private static func lens(_ kinds: [LensLayer.Kind], _ strength: Double, x: Double = 0.7, y: Double = 0.85) -> Lens {
        var lens = Lens()
        lens.layers = kinds.map { kind in
            var layer = LensLayer(kind)
            (layer.strength, layer.x, layer.y) = (strength, x, y)
            return layer
        }
        return lens
    }

    /// A light and a grey line on black.
    private var night: CIImage {
        let grey = CIColor(red: 0.6, green: 0.6, blue: 0.6)
        return CIImage(color: .white).cropped(to: CGRect(x: 205, y: 165, width: 8, height: 8))
            .composited(over: CIImage(color: grey).cropped(to: CGRect(x: 270, y: 0, width: 4, height: 200)))
            .composited(over: CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 200)))
    }

    private func through(_ image: CIImage, _ change: (inout Lens) -> Void) -> CIImage {
        var edit = PhotoEdit()
        change(&edit.lens)
        return edit.apply(to: image, grade: Grade(PhotoEdit(), look: nil))
    }

    @Test func lensEffectsKeepTheFrameAndThePlainParts() {
        let frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        let grey = CIImage(color: CIColor(red: 0.4, green: 0.4, blue: 0.4)).cropped(to: frame)
        let plain = pixel(of: grey, at: CGPoint(x: 150, y: 100))
        for kind in LensLayer.Kind.allCases {
            #expect(through(night) { $0 = Self.lens([kind], 1) }.extent == frame)
            // The others shine on any photo.
            guard !kind.isLight || kind == .streaks || kind == .cross else { continue }
            // Nothing to blur, to part or to shine, up to the last pixel.
            for spot in [(0, 0), (299, 199), (150, 100), (0, 100)] {
                let result = pixel(of: through(grey) { $0 = Self.lens([kind], 1) }, at: CGPoint(x: spot.0, y: spot.1))
                #expect(isClose(result, plain, by: 0.02), "\(kind) at \(spot): \(result)")
            }
        }
    }

    @Test func lensEffectsDoWhatTheySay() {
        func color(_ x: Double, _ y: Double, _ change: (inout Lens) -> Void) -> SIMD3<Float> {
            pixel(of: through(night, change), at: CGPoint(x: x, y: y))
        }
        // Blue, to the sides of a light but not above it.
        let streak = color(180, 169) { $0 = Self.lens([.streaks], 1) }
        #expect(streak.z > 0.1 && streak.z > streak.x + 0.03, "\(streak)")
        #expect(color(209, 120) { $0 = Self.lens([.streaks], 1) }.z < 0.03)
        // Warm, away from the light, and only where something bright lets it through.
        let ray = color(204, 162) { $0 = Self.lens([.rays], 1, x: 0.75, y: 0.95) }
        #expect(ray.x > 0.05 && ray.x > ray.z, "\(ray)")
        #expect(color(30, 20) { $0 = Self.lens([.rays], 1) }.x < 0.03)
        // The flare follows its light, and leaves only a faint spot on the other side.
        #expect(color(30, 180) { $0 = Self.lens([.flare], 1, x: 0.1, y: 0.9) }.x > 0.8)
        #expect(color(30, 180) { $0 = Self.lens([.flare], 1, x: 0.9, y: 0.1) }.x < 0.5)
        // Lines near the edge get softer, and the middle doesn't.
        let line = color(272, 180) { _ in }.x
        #expect(color(272, 180) { $0 = Self.lens([.swirl], 1) }.x < line - 0.1)
        // Around the corner itself, moved ones leave it alone.
        for kind in [LensLayer.Kind.swirl, .softEdges, .fringe] {
            var corner = LensLayer(kind)
            corner.strength = 1
            Crop().move(&corner, 272.0 / 300 - 0.5, 0.4, in: CGSize(width: 300, height: 200))
            #expect(abs(color(272, 180) { $0.layers = [corner] }.x - line) < 0.02, "\(kind)")
        }
        #expect(color(272, 180) { $0 = Self.lens([.softEdges], 1) }.x < line - 0.03)
        // The largest leaves more of the photo alone.
        var wide = LensLayer(.softEdges)
        (wide.strength, wide.size) = (1, 1)
        #expect(color(272, 180) { $0.layers = [wide] }.x > color(272, 180) { $0 = Self.lens([.softEdges], 1) }.x + 0.02)
        let middle = CIImage(color: .white).cropped(to: CGRect(x: 148, y: 98, width: 4, height: 4)).composited(over: night)
        #expect(pixel(of: through(middle) { $0 = Self.lens([.swirl, .softEdges], 1) }, at: CGPoint(x: 150, y: 100)).x > 0.95)
        // Red moves out and blue moves in.
        let (inside, outside) = (color(269, 100) { $0 = Self.lens([.fringe], 1) }, color(274, 100) { $0 = Self.lens([.fringe], 1) })
        #expect(inside.z > inside.x + 0.1 && outside.x > outside.z + 0.1, "\(inside) \(outside)")
    }

    @Test func everyLightShines() {
        let frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        let dark = CIImage(color: .black).cropped(to: frame)
        func brightest(_ lens: Lens) -> Float {
            let filter = CIFilter.areaMaximum()
            filter.inputImage = through(dark) { $0 = lens }
            filter.extent = frame
            return filter.outputImage.map { pixel(of: $0, at: CGPoint(x: 0, y: 0)).max() } ?? 0
        }
        // These three only make the photo's own lights shine.
        for kind in LensLayer.Kind.allCases where kind.isLight && ![.rays, .streaks, .cross].contains(kind) {
            #expect(brightest(Self.lens([kind], 1)) > 0.15, "\(kind)")
        }
        // From outside the photo, a glow still reaches into it.
        #expect(brightest(Self.lens([.glow], 1, x: 1.1, y: 0.5)) > 0.15)
    }

    @Test func layersHaveTheirOwnSettings() {
        let black = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 200))
        var lens = Self.lens([.glow, .glow], 1, x: 0.1, y: 0.5)
        lens.layers[0].tint = [1, 0, 0]
        (lens.layers[1].tint, lens.layers[1].x) = ([0, 0, 1], 0.9)
        func color(_ x: Double) -> SIMD3<Float> { pixel(of: through(black) { $0 = lens }, at: CGPoint(x: x, y: 100)) }
        #expect(color(30).x > 0.5 && color(30).z < 0.1, "\(color(30))")
        #expect(color(270).z > 0.5 && color(270).x < 0.1, "\(color(270))")
        lens.layers[1].isHidden = true
        #expect(color(270).z < 0.05)
        // The same photo every time, and another one after a shuffle.
        var one = Self.lens([.bokeh], 1)
        let first = Self.bytes(through(black) { $0 = one })
        #expect(first == Self.bytes(through(black) { $0 = one }))
        one.layers[0].seed += 1
        #expect(first != Self.bytes(through(black) { $0 = one }))
    }

    @Test func fingersMoveScaleAndTurnALayer() {
        let black = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 200))
        func drawn(_ layer: LensLayer) -> Data? { Self.bytes(through(black) { $0.layers = [layer] }) }
        for kind in LensLayer.Kind.allCases where kind.drifts || kind == .fog {
            let start = LensLayer(kind)
            var moved = start
            moved.move(0.2, 0)
            #expect(drawn(moved) != drawn(start), "\(kind)")
        }
        // Rain never runs out, and a light stops at the edge of its reach.
        var rain = LensLayer(.rain)
        for _ in 0..<7 { rain.move(0.4, -0.4) }
        #expect((0...1).contains(rain.x) && (0...1).contains(rain.y))
        var flare = LensLayer(.flare)
        flare.move(9, -9)
        #expect(flare.x == 2 && flare.y == -1)
        // Fingers twice as far apart make it twice as large.
        let before = rain.scale
        rain.grow(by: 2)
        #expect(abs(rain.scale / before - 2) < 0.001)
        rain.turn(by: 170)
        rain.turn(by: 20)
        #expect(abs(rain.turn + 170) < 0.001)
        flare.turn(by: 20)
        #expect(flare.turn == 0)
    }

    private static func bytes(_ image: CIImage) -> Data? {
        CIContext().createCGImage(image, from: image.extent)?.dataProvider?.data as Data?
    }

    @Test func lensEffectsOfEarlierVersionsBecomeLayers() throws {
        let old = #"{"rays":0.4,"flare":0.6,"streaks":0,"swirl":0,"softEdges":0.2,"fringe":0,"lightX":0.1,"lightY":0.9}"#
        let lens = try JSONDecoder().decode(Lens.self, from: Data(old.utf8))
        #expect(lens.layers.map(\.kind) == [.softEdges, .rays, .flare])
        #expect(lens.layers.map(\.strength) == [0.2, 0.4, 0.6])
        #expect(lens.layers[1].x == 0.1 && lens.layers[2].y == 0.9)
        #expect(try JSONDecoder().decode(Lens.self, from: JSONEncoder().encode(lens)) == lens)
    }

    @Test func hazeCanBeCleared() {
        // A dark half next to a bright one, both washed out.
        let frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        let dark = CIImage(color: CIColor(red: 0.45, green: 0.45, blue: 0.45)).cropped(to: CGRect(x: 0, y: 0, width: 150, height: 200))
        let photo = dark.composited(over: CIImage(color: CIColor(red: 0.65, green: 0.65, blue: 0.65)).cropped(to: frame))
        var edit = PhotoEdit()
        edit.effects.haze = -1
        let result = edit.apply(to: photo, grade: Grade(PhotoEdit(), look: nil))
        func gap(_ image: CIImage) -> Float { pixel(of: image, at: CGPoint(x: 155, y: 100)).x - pixel(of: image, at: CGPoint(x: 144, y: 100)).x }
        #expect(gap(result) > gap(photo) + 0.03)
    }

    @Test func editsOfEarlierVersionsOpen() throws {
        let old = #"{"color":{"exposure":0.5,"contrast":0,"highlights":0,"shadows":0,"warmth":0,"tint":0,"saturation":0,"vibrance":0},"look":"app:Mono","strength":1,"crop":{"turns":1,"isFlipped":false,"angle":0,"zoom":1,"x":0,"y":0},"sharpness":0,"vignette":0}"#
        let edit = try JSONDecoder().decode(PhotoEdit.self, from: Data(old.utf8))
        #expect(edit.color.exposure == 0.5 && edit.effects == Effects())
        #expect(edit.lens == Lens())
        #expect(edit.crop.turns == 1 && edit.crop.vertical == 0)
        #expect(edit.summary == "Look Mono, light and color, crop")
    }

    @Test func aHiddenLayerIsNoEffect() {
        var edit = PhotoEdit()
        edit.lens = Self.lens([.flare], 0.5)
        #expect(edit.summary == "Lens")
        edit.lens.layers[0].isHidden = true
        #expect(edit.summary.isEmpty)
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
