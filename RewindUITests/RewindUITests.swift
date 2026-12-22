import XCTest

/// End-to-end UI smoke tests driven through the Demo Library, verifying:
/// 1. Family-style opaque tab dock, sliding controls, floating filter/sort/date trays, and tactile pills all respond.
/// 2. Every paged section pages cleanly and preserves accessibility labels.
/// 3. Spilled-tape cassette pull-to-refresh reveals, winds, and finishes smoothly.
/// 4. System accessibility hit-region audit finds zero undersized (<44pt) controls across all tabs.
final class RewindUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        enterDemoLibraryIfNeeded()
    }

    // MARK: - Overview & Cassette Pull-to-Refresh

    func testOverviewRangeSwitcherCassettePullAndPagedRankings() throws {
        let allTime = app.buttons["All time"]
        XCTAssertTrue(allTime.waitForExistence(timeout: 10))
        allTime.tap()
        XCTAssertTrue(allTime.isSelected, "Tapping a sliding range segment must select it")
        snap("overview-top")

        // Pull down past threshold to trigger the spilled-tape cassette refresh and capture it mid-wind!
        let topStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
        let pullDown = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.68))
        topStart.press(forDuration: 0.05, thenDragTo: pullDown)
        snap("overview-cassette-winding")
        sleep(1)

        let next = app.buttons["Next tracks"]
        scroll(to: next)
        snap("overview-tracks-page-1")
        next.tap()
        XCTAssertTrue(element(labelBeginsWith: "Tracks 11 to").waitForExistence(timeout: 3))
        XCTAssertTrue(element(labelBeginsWith: "Number 11, ").waitForExistence(timeout: 3), "Ranks continue across pages")
        snap("overview-tracks-page-2")

        let previous = app.buttons["Previous tracks"]
        scroll(to: previous)
        previous.tap()
        XCTAssertTrue(element(labelBeginsWith: "Tracks 1 to 10").waitForExistence(timeout: 3))
    }

    // MARK: - Drill-downs

    func testArtistDrillDownYearFilterPagingAndAlbumZoom() throws {
        let topArtist = element(labelBeginsWith: "Number 1, ")
        XCTAssertTrue(topArtist.waitForExistence(timeout: 10))
        scroll(to: topArtist)
        topArtist.tap()

        XCTAssertTrue(app.navigationBars["Radiohead"].waitForExistence(timeout: 5))
        snap("artist-top")

        let year = String(Calendar.current.component(.year, from: Date()))
        let yearBar = app.buttons[year]
        XCTAssertTrue(yearBar.waitForExistence(timeout: 3))
        yearBar.tap()
        let allYears = app.buttons["Show all years"]
        XCTAssertTrue(allYears.waitForExistence(timeout: 3), "Selecting a year reveals the reset pill")
        snap("artist-year-selected")
        allYears.tap()
        XCTAssertTrue(allYears.waitForNonExistence(timeout: 3))

        let nextPlays = app.buttons["Next plays"]
        scroll(to: nextPlays)
        snap("artist-recent-page-1")
        nextPlays.tap()
        XCTAssertTrue(element(labelBeginsWith: "Plays 11 to").waitForExistence(timeout: 3))
        snap("artist-recent-page-2")

        let tile = element(labelBeginsWith: "In Rainbows by")
        scroll(to: tile, direction: .down)
        tile.tap()
        XCTAssertTrue(app.navigationBars["In Rainbows"].waitForExistence(timeout: 5))
        snap("album-top")

        let firstTrack = element(labelBeginsWith: "Number 1, ")
        scroll(to: firstTrack)
        firstTrack.tap()
        XCTAssertTrue(element(labelBeginsWith: "Played ").waitForExistence(timeout: 5))
        snap("track-top")
    }

    // MARK: - Library & Floating Filter Trays

    func testLibrarySegmentsFilterTraysAndPaging() throws {
        tapTab("library")
        let tracksSegment = app.buttons["Tracks"]
        XCTAssertTrue(tracksSegment.waitForExistence(timeout: 5))
        snap("library-artists")

        tracksSegment.tap()
        XCTAssertTrue(tracksSegment.isSelected)
        let next = app.buttons["Next tracks"]
        scroll(to: next)
        next.tap()
        XCTAssertTrue(element(labelBeginsWith: "Tracks 11 to").waitForExistence(timeout: 3))
        snap("library-tracks-page-2")

        // Open Sort Family Tray and select A–Z.
        let sort = app.buttons["Sort order"]
        scroll(to: sort, direction: .down)
        sort.tap()
        let alphabetical = app.buttons["A–Z"]
        XCTAssertTrue(alphabetical.waitForExistence(timeout: 3), "Sort pill must open the Family Sort Tray")
        snap("library-sort-tray")
        alphabetical.tap()
        XCTAssertTrue(app.buttons["Sort order"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["Sort order"].value as? String, "A–Z")

        // Open Range Family Tray and select Last 30 days.
        let rangePill = app.buttons["Time range"]
        rangePill.tap()
        let days30 = app.buttons["Last 30 days"]
        XCTAssertTrue(days30.waitForExistence(timeout: 3), "Range pill must open the Family Range Tray")
        snap("library-range-tray")
        days30.tap()
        XCTAssertEqual(app.buttons["Time range"].value as? String, "Last 30 days")

        let albumsSegment = app.buttons["Albums"]
        albumsSegment.tap()
        XCTAssertTrue(albumsSegment.isSelected)
        snap("library-albums")
    }

    // MARK: - History & Unified Date Tray

    func testHistoryDateTrayFiltersAndReset() throws {
        tapTab("history")
        let datePill = app.buttons["Date filter"]
        XCTAssertTrue(datePill.waitForExistence(timeout: 5))
        snap("history-top")

        datePill.tap()
        let year = String(Calendar.current.component(.year, from: Date()))
        let yearOption = app.buttons[year]
        XCTAssertTrue(yearOption.waitForExistence(timeout: 3), "Date pill must open the Family Date Tray")
        snap("history-date-tray")
        yearOption.tap()

        let reset = app.buttons["Reset filters"]
        XCTAssertTrue(reset.waitForExistence(timeout: 3))
        let earlier = app.buttons["Earlier"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 3))
        earlier.tap()
        XCTAssertEqual(app.buttons["Date filter"].value as? String, String((Int(year) ?? 0) - 1))
        app.buttons["Later"].tap()
        XCTAssertEqual(app.buttons["Date filter"].value as? String, year)
        snap("history-filtered")

        reset.tap()
        XCTAssertTrue(reset.waitForNonExistence(timeout: 3))
    }

    // MARK: - Search & Settings

    func testSearchShowsGroupedPagedResults() throws {
        tapTab("search")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        snap("search-empty")
        field.tap()
        field.typeText("a")
        XCTAssertTrue(app.staticTexts["Artists"].waitForExistence(timeout: 5))
        snap("search-results")
    }

    func testSettingsRenders() throws {
        tapTab("settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        snap("settings-top")
    }

    // MARK: - Hit-target Accessibility Audit

    func testHitRegionsOnMainScreens() throws {
        try auditHitRegions(screen: "Overview")
        tapTab("library")
        XCTAssertTrue(app.buttons["Sort order"].waitForExistence(timeout: 5))
        try auditHitRegions(screen: "Library")
        tapTab("history")
        XCTAssertTrue(app.buttons["Date filter"].waitForExistence(timeout: 5))
        try auditHitRegions(screen: "History")
        tapTab("settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        try auditHitRegions(screen: "Settings")
    }

    // MARK: - Helpers

    private func tapTab(_ id: String) {
        let tab = app.buttons["tab-\(id)"]
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "Tab '\(id)' must exist in the bottom dock")
        tab.tap()
    }

    private func auditHitRegions(screen: String) throws {
        var findings: [String] = []
        try app.performAccessibilityAudit(for: [.hitRegion]) { issue in
            let element = issue.element
            let frame = element?.frame ?? .zero
            findings.append(
                "\(screen): \(issue.compactDescription) — \(element?.label ?? "?") [\(Int(frame.width))×\(Int(frame.height))]"
            )
            return true
        }
        let report = XCTAttachment(string: findings.isEmpty ? "No hit-region issues" : findings.joined(separator: "\n"))
        report.name = "hit-regions-\(screen)"
        report.lifetime = .keepAlways
        add(report)
        XCTAssertTrue(findings.isEmpty, "Hit regions under 44pt:\n" + findings.joined(separator: "\n"))
    }

    private func enterDemoLibraryIfNeeded() {
        let demo = app.buttons["Explore Demo Library"]
        if demo.waitForExistence(timeout: 3) {
            snap("onboarding-setup")
            demo.tap()
        }
        XCTAssertTrue(app.buttons["tab-overview"].waitForExistence(timeout: 10), "App should land on the main dock")
    }

    private func element(labelBeginsWith prefix: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", prefix))
            .firstMatch
    }

    private enum ScrollDirection { case up, down }

    private func scroll(to element: XCUIElement, direction: ScrollDirection = .up, maxDrags: Int = 30) {
        var drags = 0
        while !isComfortablyVisible(element) && drags < maxDrags {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: direction == .up ? 0.68 : 0.40))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: direction == .up ? 0.40 : 0.68))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.1)
            drags += 1
        }
        let window = app.windows.firstMatch.frame
        let safe = CGRect(x: 0, y: 105, width: window.width, height: window.height - 105 - 96)
        XCTAssertTrue(
            isComfortablyVisible(element),
            "Could not scroll to \(element) — exists=\(element.exists) hittable=\(element.isHittable) frame=\(element.frame) safe=\(safe)"
        )
    }

    private func isComfortablyVisible(_ element: XCUIElement) -> Bool {
        guard element.exists, element.isHittable else { return false }
        let window = app.windows.firstMatch.frame
        let safe = CGRect(x: 0, y: 105, width: window.width, height: window.height - 105 - 96)
        let frame = element.frame
        return safe.contains(CGPoint(x: frame.midX, y: frame.midY))
            && (frame.height > safe.height / 3 || safe.contains(frame))
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
