import XCTest

/// Captures App Store screenshots by driving the real UI with known test
/// plates (live network required). Extract with:
/// `xcrun xcresulttool export attachments --path <bundle>.xcresult --output-path <dir>`
final class ScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The app under test, launched past the first-run guide.
    private func makeApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-hasSeenOnboarding", "YES"]
        return app
    }

    private func shoot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func search(_ app: XCUIApplication, plate: String) {
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "plate field not found")
        field.tap()
        field.typeText(plate)
        let searchButton = app.buttons["חיפוש"].firstMatch
        XCTAssertTrue(searchButton.waitForExistence(timeout: 5), "search button not found")
        searchButton.tap()
        // ResultView is up once "חיפוש חדש" exists.
        let newSearch = app.buttons.matching(
            NSPredicate(format: "label CONTAINS 'חיפוש חדש'")).firstMatch
        XCTAssertTrue(newSearch.waitForExistence(timeout: 30), "result view for \(plate) did not load")
        sleep(3) // let the optional sections (price/spec/range) fill in
    }

    func testCaptureScreenshots() throws {
        let app = makeApp()
        app.launch()
        sleep(2)
        shoot("01-home")

        search(app, plate: "5970065")
        shoot("02-result-top")
        app.swipeUp()
        sleep(1)
        shoot("03-result-details")
        app.swipeUp()
        sleep(1)
        shoot("04-result-more")

        app.terminate()
        app.launch()
        search(app, plate: "3256880")
        for _ in 0..<4 { app.swipeUp() }
        sleep(1)
        shoot("05-safety")

        app.terminate()
        app.launch()
        search(app, plate: "94230401")
        shoot("06-recall")
    }

    /// The ownership/mileage section sits just below the plate header — a full
    /// swipe overshoots it, so scroll with small precise drags instead.
    func testOwnershipScroll() throws {
        let app = makeApp()
        app.launch()
        search(app, plate: "3256880")
        var step = 0
        func drag(by dy: CGFloat) {
            step += 1
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75 - dy))
            start.press(forDuration: 0.1, thenDragTo: end)
            sleep(2)
            shoot("fine-\(step)")
        }
        drag(by: 0.30)
        drag(by: 0.04)
        drag(by: 0.04)
    }

    /// Copy-toast (transient, 2.5 s), pinned "הרכב שלי" card, home-screen widget.
    func testExtraScreens() throws {
        let app = makeApp()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launch()

        // 1. The copied-to-clipboard toast — shoot immediately after load.
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("5970065")
        app.buttons["חיפוש"].firstMatch.tap()
        let newSearch = app.buttons.matching(
            NSPredicate(format: "label CONTAINS 'חיפוש חדש'")).firstMatch
        XCTAssertTrue(newSearch.waitForExistence(timeout: 30))
        shoot("08-copied")

        // 2. Pin as "הרכב שלי" (allow the notification permission alert), then
        //    the home screen shows the my-car card.
        let pin = app.buttons["סימון כרכב שלי"].firstMatch
        if pin.exists {  // already pinned on reruns — don't toggle it off
            pin.tap()
            let allow = springboard.alerts.buttons["Allow"]
            if allow.waitForExistence(timeout: 5) { allow.tap() }
        }
        sleep(2)
        app.terminate()
        app.launch()
        sleep(3)
        shoot("09-mycar")

        // 3. Home-screen widget: add via the widget gallery.
        app.terminate()
        XCUIDevice.shared.press(.home)
        sleep(1)
        XCUIDevice.shared.press(.home)
        sleep(1)

        // Enter jiggle mode — try several spots; an app icon under the press
        // opens a context menu instead, so verify Edit/Done actually appeared.
        var jiggling = false
        for spot in [CGVector(dx: 0.9, dy: 0.8), CGVector(dx: 0.5, dy: 0.85),
                     CGVector(dx: 0.1, dy: 0.75)] where !jiggling {
            springboard.coordinate(withNormalizedOffset: spot).press(forDuration: 2.0)
            sleep(2)
            jiggling = springboard.buttons["Edit"].exists
                || springboard.buttons["Add Widget"].exists
                || springboard.buttons["Done"].exists
            if !jiggling {  // dismiss a stray context menu
                springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
                sleep(1)
            }
        }
        shoot("dbg-jiggle")
        XCTAssertTrue(jiggling, "never entered home-screen edit mode")

        if springboard.buttons["Edit"].exists {
            springboard.buttons["Edit"].tap()
            sleep(1)
        }
        if springboard.buttons["Add Widget"].waitForExistence(timeout: 3) {
            springboard.buttons["Add Widget"].tap()
        }
        // chronod fills the gallery lazily on simulators — poll up to ~45 s.
        var waited = 0
        while springboard.cells.count == 0 && waited < 45 {
            sleep(3)
            waited += 3
        }
        sleep(3)
        shoot("dbg-gallery")

        // Only a hittable match counts — the app's home-screen icon behind the
        // sheet has the same label with a zero frame.
        let byLabel = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'מספר רכב'"))
        func hittableEntry() -> XCUIElement? {
            byLabel.allElementsBoundByIndex.first { $0.isHittable }
        }
        var entry = hittableEntry()
        var tries = 0
        while entry == nil && tries < 30 {
            springboard.swipeUp(velocity: .slow)
            tries += 1
            entry = hittableEntry()
        }
        shoot("dbg-entry")
        guard let entry else {
            XCTFail("widget gallery entry not found")
            return
        }
        entry.tap()
        sleep(2)
        // Page from the small widget to the medium one.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
            .press(forDuration: 0.1,
                   thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)))
        sleep(2)
        shoot("dbg-detail")
        // The home screen's own "Add Widget" button shares the label, so tap
        // the sheet's button by position.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.913)).tap()
        sleep(3)
        shoot("dbg-added")
        XCUIDevice.shared.press(.home)
        sleep(1)
        XCUIDevice.shared.press(.home)
        sleep(2)
        shoot("10-widget")
    }
}

extension ScreenshotTests {
    /// Walks the first-run guide and captures each step.
    func testOnboarding() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-hasSeenOnboarding", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["בואו נתחיל"].waitForExistence(timeout: 10))
        sleep(1)
        shoot("ob-1-welcome")
        app.buttons["בואו נתחיל"].tap()
        for n in 2...4 {
            sleep(2)
            shoot("ob-\(n)")
            app.buttons["המשך"].tap()
        }
        sleep(1)
        shoot("ob-5-try")
    }

    /// Lot mode by manual entry (the simulator has no camera): add two cars,
    /// select both, open the comparison.
    func testLotMode() throws {
        let app = makeApp()
        app.launch()
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS 'סריקה במגרש'")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        let field = app.textFields["או הקלידו מספר רכב"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        for plate in ["5970065", "3256880"] {
            field.tap()
            field.typeText(plate)
            app.buttons["הוספה"].tap()
        }
        sleep(12)
        shoot("lot-1-list")
        let pick = app.buttons.matching(NSPredicate(format: "label == 'בחירה להשוואה'"))
        pick.element(boundBy: 0).tap()
        pick.element(boundBy: 0).tap()
        sleep(1)
        shoot("lot-2-selected")
        app.buttons["השוואה בין שני הרכבים"].tap()
        sleep(4)
        shoot("lot-3-compare")
    }

    /// App Store screenshot 02: the scanner reading a plate. The simulator
    /// camera is black, so `-demoScanner YES` swaps in a photo of a car with
    /// plate 11-111-11 (Debug only). The simulator reads the photo straight
    /// from the repo.
    func testScannerDemo() throws {
        let app = makeApp()
        let photo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/AppStoreAssets/scanner-car.jpg").path
        app.launchArguments += ["-demoScanner", "YES", "-demoScannerImage", photo]
        app.launch()
        let camera = app.buttons["סריקת לוחית רישוי במצלמה"]
        XCTAssertTrue(camera.waitForExistence(timeout: 10), "scanner button not found")
        camera.tap()
        XCTAssertTrue(app.buttons["אישור המספר שזוהה"].waitForExistence(timeout: 5))
        sleep(2)
        shoot("as-2-scanner")
    }

    /// App Store screenshots 01, 02, 03, 05 and 06 for version 1.1. Run on a
    /// 6.9" simulator with a fresh install, so no history or pinned car shows.
    /// `testExtraScreens` takes 04 (the widget) and 07 (the my-car card).
    func testAppStore11() throws {
        let app = makeApp()

        func tab(_ name: String) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), "tab \(name) not found")
            button.tap()
            sleep(2)
        }

        // 1. The report with the buyer's summary.
        app.launch()
        search(app, plate: "5970065")
        shoot("as-1-summary")

        // 2. The ownership timeline.
        app.terminate()
        app.launch()
        search(app, plate: "3256880")
        tab("היסטוריה")
        shoot("as-2-history")

        func dragUp(_ dy: CGFloat) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7 - dy))
            start.press(forDuration: 0.1, thenDragTo: end)
            sleep(1)
        }

        // 6. The spec tab, on the same car (no recall banner above it).
        app.terminate()
        app.launch()
        search(app, plate: "3256880")
        tab("מפרט")
        dragUp(0.17)
        shoot("as-6-specs")

        // 3. An open recall.
        app.terminate()
        app.launch()
        search(app, plate: "94230401")
        shoot("as-3-recall")

        // 5. Lot mode with three cars.
        app.terminate()
        app.launch()
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS 'סריקה במגרש'")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        let field = app.textFields["או הקלידו מספר רכב"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        for plate in ["5970065", "3256880", "94230401"] {
            field.tap()
            field.typeText(plate)
            app.buttons["הוספה"].tap()
        }
        sleep(15)
        // Hide the number pad: a slow drag down the list dismisses it.
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)))
        sleep(2)
        shoot("as-5-lot")
    }
}

extension ScreenshotTests {
    /// The report's tab bar, trim badge and price range. `REPORT_PLATES` is a
    /// comma-separated list to look at other cars.
    func testReportTabs() throws {
        let plates = (ProcessInfo.processInfo.environment["REPORT_PLATES"] ?? "3256880")
            .split(separator: ",").map(String.init)
        for plate in plates {
            let app = makeApp()
            app.launch()
            search(app, plate: plate)
            shoot("tabs-\(plate)-summary")
            app.swipeUp()
            sleep(1)
            shoot("tabs-\(plate)-price")
            for tab in ["היסטוריה", "מפרט"] {
                app.buttons[tab].firstMatch.tap()
                sleep(1)
                XCTAssertTrue(app.buttons[tab].firstMatch.isSelected)
                shoot("tabs-\(plate)-\(tab == "מפרט" ? "specs" : "history")")
            }
            app.terminate()
        }
    }
}
