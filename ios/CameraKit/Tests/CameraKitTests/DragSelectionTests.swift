import CameraKit
import Testing

struct DragSelectionTests {
    private let order = ["a", "b", "c", "d", "e"]

    @Test func choosesAllOnTheWay() {
        let drag = DragSelection(from: "b", selected: ["e"])
        #expect(drag.selection(to: "b", in: order) == ["b", "e"])
        #expect(drag.selection(to: "d", in: order) == ["b", "c", "d", "e"])
        // Going back, and past the start.
        #expect(drag.selection(to: "c", in: order) == ["b", "c", "e"])
        #expect(drag.selection(to: "a", in: order) == ["a", "b", "e"])
    }

    @Test func startingOnAChosenPhotoLetsGo() {
        let drag = DragSelection(from: "c", selected: ["a", "c", "d"])
        #expect(drag.selection(to: "e", in: order) == ["a"])
        // A photo it passed is as it was before.
        #expect(drag.selection(to: "c", in: order) == ["a", "d"])
    }

    @Test func ignoresPhotosThatAreGone() {
        let drag = DragSelection(from: "b", selected: [])
        #expect(drag.selection(to: "z", in: order) == nil)
        #expect(drag.selection(to: "c", in: ["a", "c"]) == nil)
    }
}
