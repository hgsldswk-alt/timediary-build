import XCTest

final class FlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        executionTimeAllowance = 900
    }

    private func launch(_ options: [String], language: String = "en", reset: Bool = true) {
        app = XCUIApplication()
        let locale = ["en": "en_US", "zh-Hans": "zh_CN", "zh-Hant": "zh_TW", "ja": "ja_JP"][language] ?? "en_US"
        app.launchArguments = ["-ui-test", "-AppleLanguages", "(\(language))", "-AppleLocale", locale] + (reset ? ["-reset"] : []) + options
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id)
        if !target.waitForExistence(timeout: 4) {
            let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
            for _ in 0..<5 where !target.exists && list.exists { list.swipeUp() }
        }
        XCTAssertTrue(target.waitForExistence(timeout: 4), id, file: file, line: line)
        let until = Date().addingTimeInterval(5)
        while !target.isHittable && Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
        target.tap()
    }

    private func tab(_ index: Int) {
        let button = app.tabBars.buttons.element(boundBy: index)
        XCTAssertTrue(button.waitForExistence(timeout: 6))
        button.tap()
    }

    private func shot(_ name: String) {
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func showTodayJournal() {
        XCTAssertTrue(element("today.title").waitForExistence(timeout: 8))
        let jump = element("journal.jump")
        for _ in 0..<2 where !jump.isHittable {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.84))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.60))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        tap("journal.jump")
        XCTAssertTrue(element("journal.card").waitForExistence(timeout: 8))
    }


    func testDragFillsBlocksAndNoteOpensOnSecondTap() {
        launch([])
        XCTAssertTrue(element("today.title").waitForExistence(timeout: 8))
        let logged = element("today.logged")
        let before = logged.label
        tap("chip.work")
        let grid = element("today.grid")
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let start = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.40))
        let end = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.55))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertNotEqual(logged.label, before, "dragging should fill several blocks")
        grid.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45)).tap()
        let note = element("cell.note")
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText("Report")
        tap("cell.done")
        XCTAssertFalse(element("cell.note").waitForExistence(timeout: 1.5))
    }

    func testCopyYesterdayAndTimer() {
        launch(["-seed", "-pro"])
        XCTAssertTrue(element("today.title").waitForExistence(timeout: 8))
        let logged = element("today.logged").label
        tap("today.copy")
        XCTAssertNotEqual(element("today.logged").label, logged)
        tap("today.timer")
        let work = app.sheets.firstMatch.buttons["Work"]
        XCTAssertTrue(work.waitForExistence(timeout: 5))
        work.tap()
        XCTAssertTrue(element("today.timer.stop").waitForExistence(timeout: 5))
        tap("today.timer.stop")
        XCTAssertTrue(element("today.timer").waitForExistence(timeout: 5))
    }

    func testFreeVersionLocksYearAndStatsHistory() {
        launch(["-seed"])
        tab(1)
        let year = app.segmentedControls.buttons.element(boundBy: 2)
        year.tap()
        XCTAssertTrue(element("year.unlock").waitForExistence(timeout: 5))
        tap("year.unlock")
        XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 5))
        tap("paywall.close")
        tap("year.shareButton")
        XCTAssertTrue(element("share.preview").waitForExistence(timeout: 8))
        tap("share.close")
        tap("year.shareButton")
        XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 5))
        tap("paywall.close")
        tab(2)
        app.segmentedControls.buttons.element(boundBy: 2).tap()
        XCTAssertTrue(element("stats.unlock").waitForExistence(timeout: 5))
    }

    func testSettingsAddActivityAndActivityLimit() {
        launch(["-pro"])
        tab(3)
        tap("settings.activity.add")
        let name = element("activity.name")
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Piano")
        tap("activity.done")
        tab(0)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Piano'")).firstMatch.waitForExistence(timeout: 5))
    }

    func testFreeActivityLimitOpensPaywall() {
        launch([])
        tab(3)
        tap("settings.activity.add")
        XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 5))
    }

    func testFirstOpenPaywallCanBeClosed() {
        launch(["-first-paywall"])
        XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 8))
        shot("paid-01-paywall")
        tap("paywall.close")
        XCTAssertTrue(element("today.title").waitForExistence(timeout: 5))
    }

    func testJournalPersistsAfterRelaunch() {
        launch([])
        showTodayJournal()
        tap("journal.mood.4")
        let text = app.textViews["journal.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 6))
        text.tap()
        text.typeText("A good walk by the river.")
        tap("journal.done")
        app.terminate()

        launch([], reset: false)
        showTodayJournal()
        XCTAssertTrue(element("journal.mood.4").isSelected)
        XCTAssertEqual(app.textViews["journal.text"].value as? String, "A good walk by the river.")
    }

    func testFourthPhotoAcrossDifferentCellsOpensPaywall() {
        launch(["-seed-journal"])
        let grid = element("today.grid")
        XCTAssertTrue(grid.waitForExistence(timeout: 8))
        let point = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.15))
        point.tap()
        point.tap()
        XCTAssertTrue(element("cell.note").waitForExistence(timeout: 6))
        if !element("cell.photos.testAdd").isHittable { app.sheets.firstMatch.swipeUp() }
        tap("cell.photos.testAdd")
        XCTAssertFalse(element("paywall.title").exists)
        tap("cell.photos.testAdd")
        XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 6))
    }

    func testPhotoWallOpensDay() {
        launch(["-seed-journal", "-tab-year"])
        app.segmentedControls.buttons.element(boundBy: 3).tap()
        tap("journal.photoWall.day")
        XCTAssertTrue(element("journal.day").waitForExistence(timeout: 6))
    }

    func testSearchFindsJournalText() {
        launch(["-seed-journal"])
        tap("journal.search")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 6))
        search.tap()
        search.typeText("jasmine")
        tap("journal.search.result")
        XCTAssertTrue(element("journal.day").waitForExistence(timeout: 6))
    }

    func testJournalScreenshotsAndAnniversaryGate() {
        launch(["-seed", "-seed-journal"])
        tap("journal.anniversary.locked")
        XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 6))

        launch(["-seed", "-seed-journal", "-pro"])
        XCTAssertTrue(element("journal.anniversary").waitForExistence(timeout: 6))
        shot("paid-03-onthisday")
        tap("journal.anniversary")
        XCTAssertTrue(element("journal.day").waitForExistence(timeout: 6))

        launch(["-seed", "-seed-journal", "-pro"])
        showTodayJournal()
        shot("paid-02-journal")

        launch(["-seed", "-seed-journal", "-tab-stats"])
        tap("journal.review.week")
        XCTAssertTrue(element("share.preview").waitForExistence(timeout: 8))
        shot("paid-04-review")
    }

    func testReviewDemo() {
        let started = ProcessInfo.processInfo.systemUptime
        launch(["-seed"])
        XCTAssertTrue(element("today.title").waitForExistence(timeout: 8))
        sleep(2)

        showTodayJournal()
        sleep(2)
        tap("journal.mood.4")
        XCTAssertTrue(element("journal.mood.4").isSelected)
        sleep(2)
        let journal = app.textViews["journal.text"]
        XCTAssertTrue(journal.waitForExistence(timeout: 6))
        journal.tap()
        sleep(2)
        let entry = "I took a walk by the river after lunch."
        journal.typeText(entry)
        sleep(2)
        tap("journal.done")
        XCTAssertEqual(journal.value as? String, entry)
        sleep(2)

        tab(2)
        XCTAssertTrue(element("stats.donut").waitForExistence(timeout: 8))
        sleep(2)
        tap("journal.review.week")
        XCTAssertTrue(element("share.preview").waitForExistence(timeout: 8))
        XCTAssertTrue(element("share.send").isHittable)
        sleep(2)
        tap("share.close")
        sleep(2)

        let month = app.segmentedControls.buttons.element(boundBy: 2)
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        month.tap()
        XCTAssertTrue(element("stats.unlock").waitForExistence(timeout: 5))
        sleep(2)
        tap("stats.unlock")
        XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 5))
        XCTAssertTrue(element("paywall.buy").isHittable)
        sleep(2)
        tap("paywall.close")
        sleep(2)
        XCTAssertFalse(element("paywall.title").exists)

        tab(3)
        XCTAssertTrue(element("settings.pro").waitForExistence(timeout: 5))
        sleep(2)
        let form = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 5))
        let contact = element("settings.feedback")
        for _ in 0..<10 {
            if contact.isHittable { break }
            form.swipeUp()
            sleep(2)
        }
        XCTAssertTrue(contact.isHittable)
        sleep(2)

        let privacyText = "No account, no ads, no tracking. "
            + "Your diary stays on your iPhone and, if you turn it on, in your own iCloud."
        let privacy = app.staticTexts[privacyText]
        for _ in 0..<3 {
            if privacy.isHittable { break }
            form.swipeUp()
            sleep(2)
        }
        XCTAssertTrue(privacy.isHittable)
        sleep(2)
        while ProcessInfo.processInfo.systemUptime - started < 60 {
            sleep(2)
        }
    }


    func testStoreShots() {
        for language in ["en", "zh-Hans", "zh-Hant", "ja"] {
            launch(["-seed", "-seed-journal", "-pro"], language: language)
            XCTAssertTrue(element("today.title").waitForExistence(timeout: 10))
            showTodayJournal()
            shot("store-\(language)-01-today")

            launch(["-seed", "-pro", "-tab-year"], language: language)
            XCTAssertTrue(element("year.wall").waitForExistence(timeout: 10))
            shot("store-\(language)-02-year")

            launch(["-seed", "-pro", "-tab-stats"], language: language)
            XCTAssertTrue(element("stats.donut").waitForExistence(timeout: 10))
            shot("store-\(language)-03-stats")

            launch(["-seed", "-pro", "-tab-year"], language: language)
            tap("year.shareButton")
            XCTAssertTrue(element("share.preview").waitForExistence(timeout: 10))
            shot("store-\(language)-04-share")

            launch(["-seed", "-first-paywall"], language: language)
            XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 10))
            shot("store-\(language)-05-paywall")
        }
    }

    func testTypographyAudit() {
        for language in ["en", "ja"] {
            launch(["-seed", "-seed-journal", "-pro"], language: language)
            XCTAssertTrue(element("today.title").waitForExistence(timeout: 10))
            shot("audit-\(language)-01-today")
            showTodayJournal()
            shot("audit-\(language)-02-journal")
            for (n, tab) in [("03-year", "-tab-year"), ("04-stats", "-tab-stats"), ("05-settings", "-tab-settings")] {
                launch(["-seed", "-seed-journal", "-pro", tab], language: language)
                sleep(2)
                shot("audit-\(language)-\(n)")
            }
            launch(["-seed", "-pro", "-tab-stats"], language: language)
            app.swipeUp(); sleep(1)
            shot("audit-\(language)-06-stats-lower")
            launch(["-seed", "-pro", "-tab-year"], language: language)
            tap("year.shareButton")
            XCTAssertTrue(element("share.preview").waitForExistence(timeout: 10))
            shot("audit-\(language)-07-share")
            launch(["-seed", "-first-paywall"], language: language)
            XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 10))
            shot("audit-\(language)-08-paywall")
        }
    }
}
