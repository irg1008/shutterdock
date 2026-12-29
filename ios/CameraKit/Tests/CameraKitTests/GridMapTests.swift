@testable import CameraKit
import CoreGraphics
import Testing

@Suite struct GridMapTests {
    private let map = GridMap(counts: [7, 1, 300], columns: 3, width: 375, title: 44)

    @Test func placesPhotosBelowTheirTitle() {
        #expect(map.frame(of: .init(group: 0, item: 0)).origin == CGPoint(x: 0, y: 44))
        #expect(abs(map.frame(of: .init(group: 0, item: 2)).maxX - 375) < 0.001)
        #expect(map.starts[1] == 44 + 3 * (map.cell + 2))
        #expect(map.height == map.starts[2] + 44 + 100 * (map.cell + 2))
    }

    @Test func findsEachPhotoWhereItIs() {
        for columns in 2...5 {
            let map = map.with(columns: columns)
            for place in map.places(from: 0, to: map.height) {
                let frame = map.frame(of: place)
                #expect(map.photo(at: CGPoint(x: frame.midX, y: frame.midY)) == place)
            }
            #expect(map.places(from: 0, to: map.height).count == 308)
        }
        #expect(map.photo(at: CGPoint(x: 100, y: 10)) == nil)
        #expect(map.nearest(to: CGPoint(x: 100, y: 10)) == .init(group: 0, item: 0))
        #expect(map.nearest(to: CGPoint(x: 370, y: 99_999)) == .init(group: 2, item: 299))
    }

    @Test func knowsWhenATitleIsOutOfSight() {
        #expect(!map.hasTitle(of: 2, above: map.starts[2]))
        #expect(!map.hasTitle(of: 2, above: map.starts[2] + 20))
        #expect(map.hasTitle(of: 2, above: map.starts[2] + 24))
        // Beside the handle, a title already counts as its own group.
        #expect(map.nearest(to: CGPoint(x: 0, y: map.starts[1] + 5))?.group == 1)
    }

    @Test func showsOnlyWhatIsInSight() {
        let places = map.places(from: 5000, to: 5800)
        #expect(places.allSatisfy { map.frame(of: $0).maxY >= 4998 && map.frame(of: $0).minY <= 5800 })
        #expect((18...27).contains(places.count))
        #expect(GridMap(counts: [], columns: 3, width: 375, title: 0).places(from: 0, to: 100).isEmpty)
        #expect(GridMap(counts: [4], columns: 3, width: 0, title: 0).places(from: 0, to: 100).isEmpty)
    }

    private func pinch(offset: Double, item: Int) -> GridPinch {
        GridPinch(map, at: .init(group: 2, item: item), on: .init(offset: offset, height: 812, top: 100, bottom: 80, gridTop: 300, rest: 0), choices: 2...5)
    }

    @Test func keepsThePinchedPhotoInPlace() throws {
        let pinch = pinch(offset: 6000, item: 140)
        let here = try #require(pinch.stops[3])
        #expect(here.offset == 6000)
        for columns in 2...5 { #expect(abs(try #require(pinch.stops[columns]).center.y - here.center.y) < 0.001) }
    }

    @Test func nothingJumpsOnTheWay() throws {
        let pinch = pinch(offset: 6000, item: 140)
        var last = pinch.center(at: 2)
        for number in stride(from: 2.0, through: 5, by: 0.01) {
            let next = pinch.center(at: number)
            #expect(hypot(next.x - last.x, next.y - last.y) < 5)
            last = next
            let (first, second, _) = pinch.grids(at: number)
            guard let second else { continue }
            let sizes = [first, second].map { pinch.maps[$0]!.cell * pinch.scale(of: $0, at: number) }
            #expect(abs(sizes[0] - sizes[1]) < 0.001)
        }
        #expect(pinch.scale(of: 4, at: 4) == 1)
        #expect(pinch.grids(at: 3).second == nil)
        #expect(pinch.grids(at: 3.99).cover == 1)
    }

    @Test func whatIsAboveTheGridStays() throws {
        let map = map
        let pinch = GridPinch(map, at: .init(group: 0, item: 4), on: .init(offset: -100, height: 812, top: 100, bottom: 80, gridTop: 300, rest: 0), choices: 2...5)
        for columns in 2...5 { #expect(try #require(pinch.stops[columns]).offset == -100) }
    }

    @Test func staysWithinTheList() throws {
        let end = 300 + map.height + 80 - 812
        let pinch = pinch(offset: end, item: 299)
        let five = try #require(pinch.stops[5])
        #expect(abs(five.offset - (300 + map.with(columns: 5).height + 80 - 812)) < 0.001)
    }
}
