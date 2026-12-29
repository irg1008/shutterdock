import Testing

@testable import EditKit

struct ManyEditsTests {
    private func edit(_ change: (inout PhotoEdit) -> Void) -> PhotoEdit {
        var edit = PhotoEdit()
        change(&edit)
        return edit
    }

    private func balance(_ exposure: Double) -> ColorEdit {
        var color = ColorEdit()
        color.exposure = exposure
        return color
    }

    /// Two open photos, of which the second was edited before.
    private func two() -> ManyEdits {
        var many = ManyEdits()
        many.open(0, own: PhotoEdit(), balance: balance(0.2), caption: nil)
        many.open(1, own: edit { $0.color.contrast = 0.5; $0.look = "app:Mono"; $0.crop.zoom = 2 }, balance: balance(-0.1), caption: nil)
        return many
    }

    @Test func aChangeForAllLeavesTheRestOfEachPhoto() {
        var many = two()
        many.change(0, to: edit { $0.color.exposure = 0.3 }, all: true)
        #expect(many.photos[1]?.edit == edit { $0.color.exposure = 0.3; $0.color.contrast = 0.5; $0.look = "app:Mono"; $0.crop.zoom = 2 })
        // Then one of its own.
        var second = many.photos[1]!.edit
        second.color.contrast = -0.2
        many.change(1, to: second, all: false)
        #expect(many.photos[0]?.edit.color.contrast == 0)
        #expect(many.photos[1]?.edit.color.contrast == -0.2)
        #expect(many.changesAll)
    }

    @Test func photosOpenedLaterCatchUp() {
        var many = two()
        many.change(0, to: edit { $0.color.exposure = 0.3 }, all: true)
        many.setAuto(1, at: 0, all: true)
        let color = many.photos[0]!.edit.color
        many.change(0, to: edit { $0.color = color; $0.clarity = 0.4 }, all: true)
        #expect(many.hasChanges(of: 2))
        let own = edit { $0.color.warmth = 0.6; $0.vignette = 0.1 }
        many.open(2, own: own, balance: balance(0.05), caption: nil)
        #expect(many.photos[2]?.edit == edit { $0.color.exposure = 0.05; $0.clarity = 0.4; $0.vignette = 0.1 })
        #expect(many.photos[2]?.edit == many.changed(own: own, balance: balance(0.05), caption: nil).edit)
        #expect(many.usesAuto && !many.usesCaption)
    }

    @Test func autoGivesEachItsOwnAndGoesBack() {
        var many = two()
        many.setAuto(1, at: 0, all: true)
        #expect(many.photos[0]?.edit.color.exposure == 0.2 && many.photos[1]?.edit.color.exposure == -0.1)
        #expect(many.photos[1]?.edit.color.contrast == 0)
        many.setAuto(0.5, at: 0, all: true)
        #expect(many.photos[1]?.autoAmount == 0.5 && many.photos[1]?.edit.color.contrast == 0.25)
        // Curves are no part of it.
        var curved = many.photos[1]!.edit
        curved.color.curves.red.move(1, to: Curve.Point(0.8, 1))
        many.change(1, to: curved, all: false)
        #expect(many.photos[1]?.autoAmount == 0.5)
        many.setAuto(nil, at: 1, all: false)
        #expect(many.photos[1]?.edit.color.contrast == 0.5 && many.photos[1]?.edit.color.curves == curved.color.curves)
        #expect(many.photos[1]?.autoAmount == nil && many.photos[0]?.autoAmount == 0.5)
        var byHand = many.photos[0]!.edit
        byHand.color.exposure = 0.9
        many.change(0, to: byHand, all: false)
        #expect(many.photos[0]?.autoAmount == nil)
    }

    @Test func cropAndTheLightsItMovesStayWithTheirPhoto() {
        var many = two()
        many.change(0, to: edit { $0.lens.layers = [LensLayer(.flare)] }, all: true)
        #expect(many.photos[1]?.edit.lens.layers.count == 1)
        let before = many.photos[1]?.edit
        var turned = many.photos[0]!.edit
        turned.crop.turns = 1
        many.change(0, to: turned, all: true)
        #expect(many.photos[1]?.edit == before)
    }

    @Test func pastingReplacesAllButTheCrop() {
        let photo = ManyEdits(pasting: edit { $0.color.exposure = 0.3; $0.crop.zoom = 3 })
            .changed(own: edit { $0.look = "app:Mono"; $0.crop.zoom = 2 }, balance: ColorEdit(), caption: nil)
        #expect(photo.edit == edit { $0.color.exposure = 0.3; $0.crop.zoom = 2 })
        var many = two()
        many.replace(0, with: PhotoEdit(), all: true)
        #expect(many.photos[1]?.edit == edit { $0.crop.zoom = 2 })
    }

    @Test func goingBackKeepsPhotosThatOpenedSince() {
        let before = two()
        #expect(!before.hasChanges(of: 5))
        var after = before
        after.change(0, to: edit { $0.clarity = 0.5 }, all: true)
        after.open(2, own: PhotoEdit(), balance: ColorEdit(), caption: nil)
        var back = before
        back.adopt(after)
        #expect(back.photos.count == 3 && back.photos[2]?.edit == PhotoEdit() && back.photos[0]?.edit == PhotoEdit())
    }
}
