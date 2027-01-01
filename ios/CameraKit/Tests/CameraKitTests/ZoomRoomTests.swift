import CoreGraphics
import Testing
@testable import CameraKit

struct ZoomRoomTests {
    private let screen = CGSize(width: 300, height: 600)
    private let wide = CGSize(width: 3000, height: 2000)

    /// The highest and lowest place of a photo's upper and lower edge on the screen.
    private func reach(_ photo: CGSize, _ zoom: Double) -> (top: Double, bottom: Double) {
        let spare = ZoomRoom.spare(photo: photo, screen: screen, zoom: zoom).height
        let height = photo.height * min(screen.width / photo.width, screen.height / photo.height) * zoom
        let empty = (screen.height * zoom - height) / 2
        return (empty - spare, screen.height - (empty - spare))
    }

    @Test func aPhotoThatIsNotZoomedStays() {
        #expect(ZoomRoom.spare(photo: wide, screen: screen, zoom: 1) == .zero)
    }

    @Test func aWidePhotoStaysInTheMiddleWhileItIsLowerThanTheScreen() {
        // 200 high, and 400 when zoomed: 100 free above and below.
        let edges = reach(wide, 2)
        #expect(abs(edges.top - 100) < 0.001 && abs(edges.bottom - 500) < 0.001)
        #expect(ZoomRoom.spare(photo: wide, screen: screen, zoom: 2).height == 300)
    }

    @Test func aLargeZoomReachesEveryEdgeAndNoFurther() {
        let edges = reach(wide, 5)
        #expect(abs(edges.top) < 0.001 && abs(edges.bottom - 600) < 0.001)
        #expect(ZoomRoom.spare(photo: wide, screen: screen, zoom: 5).width == 0)
    }

    @Test func aTallPhotoIsHeldSideways() {
        let spare = ZoomRoom.spare(photo: CGSize(width: 1000, height: 4000), screen: screen, zoom: 1.5)
        #expect(spare.width == 75 && spare.height == 0)
    }

    @Test func withoutAPhotoNothingIsTakenAway() {
        #expect(ZoomRoom.spare(photo: .zero, screen: screen, zoom: 3) == .zero)
    }
}
