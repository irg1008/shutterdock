import XCTest

/// Walks through the app with the simulated cameras, and keeps a screenshot of every screen.
@MainActor
final class ScreensTest: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchEnvironment["SIMULATED_CAMERAS"] = "1"
    }

    override func tearDown() async throws {
        if testRun?.hasSucceeded == false { shot("99-failed") }
    }

    private func shot(_ name: String) {
        // Lets animations and thumbnails settle.
        Thread.sleep(forTimeInterval: 1.5)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func photo(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private func exposure(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func allowPhotos() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow Full Access"]
        // A new simulator always asks, but a busy one can take a while to show it.
        XCTAssert(allow.waitForExistence(timeout: 120))
        allow.tap()
    }

    func testX30DownloadAndLibrary() {
        app.launch()
        XCTAssert(app.buttons["Connect to Fujifilm"].waitForExistence(timeout: 20))
        shot("01-cameras")
        app.buttons["How to connect Fujifilm"].tap()
        shot("02-help")
        app.buttons["Done"].firstMatch.tap()

        app.buttons["Connect to Fujifilm"].tap()
        XCTAssert(photo("DSCF2350").waitForExistence(timeout: 30))
        shot("03-gallery")

        photo("DSCF2350").tap()
        XCTAssert(app.buttons["Download"].waitForExistence(timeout: 10))
        shot("04-viewer")
        app.buttons["Photo details"].tap()
        XCTAssert(app.staticTexts["Shutter speed"].waitForExistence(timeout: 20))
        shot("28-camera-details")
        app.swipeUp()
        shot("29-more-details")
        // The first swipe goes back to the top, and the next ones close the sheet.
        for _ in 0..<4 where app.navigationBars["Details"].exists { app.swipeDown(velocity: .fast) }
        XCTAssert(app.navigationBars["Details"].waitForNonExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["Select"].tap()
        // A long press shows the photo larger, and its button selects it.
        photo("DSCF2349").press(forDuration: 1.5)
        XCTAssert(app.buttons["Select photo"].waitForExistence(timeout: 10))
        shot("16-long-press")
        app.buttons["Select photo"].tap()
        XCTAssert(app.navigationBars["1 selected"].waitForExistence(timeout: 10))
        for name in ["DSCF2348", "DSCF2347"] { photo(name).tap() }
        shot("05-selected")
        app.buttons["Download"].tap()
        allowPhotos()
        let saved = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '3 photos saved'")).firstMatch
        XCTAssert(saved.waitForExistence(timeout: 30))
        shot("06-saved")

        app.navigationBars.buttons.firstMatch.tap()
        app.tabBars.buttons["Library"].tap()
        let photos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Photo,'"))
        XCTAssert(photos.firstMatch.waitForExistence(timeout: 15))
        XCTAssertEqual(photos.count, 3)

        app.buttons["Group photos"].tap()
        app.buttons["Camera"].tap()
        XCTAssert(app.staticTexts["Fujifilm X30"].waitForExistence(timeout: 20))
        shot("20-by-camera")
        photos.firstMatch.tap()
        XCTAssert(exposure("Fujifilm X30").waitForExistence(timeout: 20))
        // The line itself opens the details.
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'ISO'")).firstMatch.tap()
        XCTAssert(app.staticTexts["Shutter speed"].waitForExistence(timeout: 10))
        shot("21-photo-details")
        app.swipeDown(velocity: .fast)
        XCTAssert(app.staticTexts["Shutter speed"].waitForNonExistence(timeout: 10))
        shot("22-library-viewer")
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssert(app.buttons["New album"].waitForExistence(timeout: 10))
        app.buttons["New album"].tap()
        app.textFields["Name"].typeText("Mountains")
        app.buttons["Create"].tap()
        XCTAssert(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mountains'")).firstMatch.waitForExistence(timeout: 10))
        app.buttons["Select"].tap()
        photos.element(boundBy: 0).tap()
        photos.element(boundBy: 1).tap()
        shot("07-library-selecting")
        app.buttons["Add to album"].tap()
        app.buttons["Mountains"].firstMatch.tap()
        let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mountains' AND label CONTAINS '2 photos'")).firstMatch
        XCTAssert(album.waitForExistence(timeout: 10))
        shot("08-library")
        album.tap()
        XCTAssert(app.navigationBars["Mountains"].waitForExistence(timeout: 10))
        shot("09-album")
    }

    func testVideo() {
        app.launch()
        XCTAssert(app.buttons["Connect to Fujifilm"].waitForExistence(timeout: 20))
        app.buttons["Connect to Fujifilm"].tap()
        XCTAssert(photo("DSCF2345").waitForExistence(timeout: 30))
        XCTAssert(photo("DSCF2345").label.hasSuffix("video"))
        photo("DSCF2345").tap()
        XCTAssert(app.buttons["Download to play"].waitForExistence(timeout: 20))
        shot("17-video")
        app.buttons["Download to play"].tap()
        allowPhotos()
        // It starts by itself once it is saved.
        XCTAssert(app.buttons["Done"].firstMatch.waitForExistence(timeout: 60))
        shot("23-playing-from-camera")
        app.buttons["Done"].firstMatch.tap()
        XCTAssert(app.buttons["Play"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssert(app.buttons["Select"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        app.tabBars.buttons["Library"].tap()
        let video = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Video,'")).firstMatch
        XCTAssert(video.waitForExistence(timeout: 15))
        shot("18-library-video")
        video.tap()
        XCTAssert(app.buttons["Play video"].waitForExistence(timeout: 20))
        app.buttons["Play video"].tap()
        XCTAssert(app.buttons["Done"].firstMatch.waitForExistence(timeout: 10))
        shot("19-playing")
    }

    func testGetAllNew() {
        app.launch()
        let get = app.buttons["Get all new"]
        let saved = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'saved'")).firstMatch

        app.buttons["Connect to Fujifilm"].tap()
        XCTAssert(get.waitForExistence(timeout: 30))
        shot("24-get-all-new")
        get.tap()
        XCTAssert(app.buttons["The latest day"].waitForExistence(timeout: 10))
        shot("25-which-photos")
        app.buttons["The latest day"].firstMatch.tap()
        allowPhotos()
        XCTAssert(saved.waitForExistence(timeout: 60))
        shot("26-all-saved")
        // Only what was taken after this counts as new, also after connecting again.
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Connect to Fujifilm"].tap()
        XCTAssert(photo("DSCF2350").waitForExistence(timeout: 30))
        XCTAssertFalse(get.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        // The simulated RAW-only photo may be refused by Photos, which must not stop the rest.
        // The whole card is more than one page of photos, and has no dates.
        app.buttons["Connect to Panasonic"].tap()
        XCTAssert(get.waitForExistence(timeout: 30))
        get.tap()
        XCTAssert(app.buttons["The newest 20"].waitForExistence(timeout: 10))
        app.buttons["Everything on the card"].firstMatch.tap()
        let all = app.staticTexts.matching(NSPredicate(format: "label MATCHES '(59 items saved|58 items saved, 1 left).*'")).firstMatch
        XCTAssert(all.waitForExistence(timeout: 180))
        shot("27-whole-card")
    }

    func testRawCameras() {
        app.launch()
        for (camera, first) in [("Nikon", "DSC_0776"), ("Panasonic", "DO0058")] {
            let connect = app.buttons["Connect to \(camera)"]
            XCTAssert(connect.waitForExistence(timeout: 20))
            connect.tap()
            if camera == "Panasonic" {
                XCTAssert(app.staticTexts["Check your camera"].waitForExistence(timeout: 20))
                shot("15-check-camera")
            }
            XCTAssert(photo(first).waitForExistence(timeout: 30))
            app.buttons["Select"].tap()
            photo(first).tap()
            XCTAssert(app.buttons["Format, JPEG"].waitForExistence(timeout: 5))
            shot("10-\(camera)")
            app.buttons["Format, JPEG"].tap()
            shot("11-\(camera)-format")
            app.buttons["JPEG"].firstMatch.tap()
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    /// Two Nikons connect the same way, and the photos say which is which.
    func testCamerasOfABrand() {
        for (kind, model, first) in [("1", "D5300", "DSC_0776"), ("v3", "1 V3", "DSC_0279")] {
            app.launchEnvironment["SIMULATED_CAMERAS"] = kind
            app.launch()
            XCTAssert(app.buttons["Connect to Nikon"].waitForExistence(timeout: 20))
            app.buttons["Connect to Nikon"].tap()
            XCTAssert(app.navigationBars["Nikon \(model)"].waitForExistence(timeout: 30))
            app.buttons["Select"].tap()
            photo(first).tap()
            app.buttons["Download"].tap()
            if kind == "1" { allowPhotos() }
            let saved = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '1 photo saved'")).firstMatch
            XCTAssert(saved.waitForExistence(timeout: 60))
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssert(photo("\(model), 1 photo").waitForExistence(timeout: 20))
        }
        XCTAssert(photo("D5300, 1 photo").exists)
        shot("30-brands")
        photo("1 V3, 1 photo").tap()
        let photos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Photo,'"))
        XCTAssert(photos.firstMatch.waitForExistence(timeout: 15))
        XCTAssertEqual(photos.count, 1)
        shot("31-one-camera")
    }

    func testAppIcon() {
        app.launch()
        XCTAssert(app.buttons["App icon"].waitForExistence(timeout: 20))
        app.buttons["App icon"].tap()
        XCTAssert(app.buttons["Dark icon"].waitForExistence(timeout: 10))
        XCTAssert(app.buttons["Dark icon"].isSelected)
        for name in ["Light icon", "Orange icon"] {
            app.buttons[name].tap()
            // iOS confirms every icon change with its own message.
            let confirm = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["OK"]
            XCTAssert(confirm.waitForExistence(timeout: 30))
            confirm.tap()
            let selected = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: app.buttons[name])
            wait(for: [selected], timeout: 10)
        }
        shot("14-app-icon")
    }

    func testUnreachableCamera() {
        app.launchEnvironment["SIMULATED_CAMERAS"] = nil
        app.launch()
        XCTAssert(app.buttons["Connect to Fujifilm"].waitForExistence(timeout: 20))
        app.buttons["Connect to Fujifilm"].tap()
        shot("12-connecting")
        XCTAssert(app.buttons["Try again"].waitForExistence(timeout: 90))
        shot("13-not-connected")
    }
}
