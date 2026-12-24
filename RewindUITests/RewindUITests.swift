import XCTest

/// End-to-end smoke tests driven through the Demo Library, so they need no server or account.
///
/// These exist mainly to guard two things that unit tests cannot see:
/// 1. Liquid Glass controls actually receive taps (a misplaced `.glassEffect` silently eats them).
/// 2. Every paged section really pages, and its pager is reachable and labelled for VoiceOver.
///
/// Run with:
/// `xcodebuild test -project Rewind.xcodeproj -scheme RewindUITests -destination "platform=iOS Simulator,name=iPhone 15 Pro"`
final class RewindUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        enterDemoLibraryIfNeeded()
    }

    // MARK: - Overview

    func testOverviewRangeSwitcherAndPagedRankings() throws {
        let allTime = app.buttons["All time"]
        XCTAssertTrue(allTime.waitForExistence(timeout: 10))
        allTime.tap()
        XCTAssertTrue(allTime.isSelected, "Tapping a glass range pill must select it")
        snap("overview-top")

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

        // Year filter: bars are buttons labelled with the year.
        let year = String(Calendar.current.component(.year, from: Date()))
        let yearBar = app.buttons[year]
        XCTAssertTrue(yearBar.waitForExistence(timeout: 3))
        yearBar.tap()
        let allYears = app.buttons["Show all years"]
        XCTAssertTrue(allYears.waitForExistence(timeout: 3), "Selecting a year reveals the reset tag")
        snap("artist-year-selected")
        allYears.tap()
        XCTAssertTrue(allYears.waitForNonExistence(timeout: 3))

        let nextPlays = app.buttons["Next plays"]
        scroll(to: nextPlays)
        snap("artist-recent-page-1")
        nextPlays.tap()
        XCTAssertTrue(element(labelBeginsWith: "Plays 11 to").waitForExistence(timeout: 3))
        snap("artist-recent-page-2")

        // Album tile → album page (zoom transition).
        let tile = element(labelBeginsWith: "In Rainbows by")
        scroll(to: tile, direction: .down)
        tile.tap()
        XCTAssertTrue(app.navigationBars["In Rainbows"].waitForExistence(timeout: 5))
        snap("album-top")

        // Album → track.
        let firstTrack = element(labelBeginsWith: "Number 1, ")
        scroll(to: firstTrack)
        firstTrack.tap()
        XCTAssertTrue(element(labelBeginsWith: "Played ").waitForExistence(timeout: 5))
        snap("track-top")
    }

    // MARK: - Library

    func testLibrarySegmentsSortMenuAndPaging() throws {
        app.tabBars.buttons["Library"].tap()
        let tracksSegment = app.buttons["Tracks"]
        XCTAssertTrue(tracksSegment.waitForExistence(timeout: 5))
        snap("library-artists")

        tracksSegment.tap()
        XCTAssertTrue(tracksSegment.isSelected, "Tapping a glass segment must select it")
        let next = app.buttons["Next tracks"]
        scroll(to: next)
        next.tap()
        XCTAssertTrue(element(labelBeginsWith: "Tracks 11 to").waitForExistence(timeout: 3))
        snap("library-tracks-page-2")

        // Sort menu pill opens and applies.
        let sort = app.buttons["Sort order"]
        scroll(to: sort, direction: .down)
        sort.tap()
        let alphabetical = app.buttons["A–Z"]
        XCTAssertTrue(alphabetical.waitForExistence(timeout: 3), "Glass menu pill must open its menu")
        alphabetical.tap()
        XCTAssertTrue(app.buttons["Sort order"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["Sort order"].value as? String, "A–Z")

        let albumsSegment = app.buttons["Albums"]
        scroll(to: albumsSegment, direction: .down)
        albumsSegment.tap()
        XCTAssertTrue(albumsSegment.isSelected)
        snap("library-albums")
    }

    // MARK: - History

    func testHistoryFiltersAndReset() throws {
        app.tabBars.buttons["History"].tap()
        let yearPill = app.buttons["Year"]
        XCTAssertTrue(yearPill.waitForExistence(timeout: 5))
        snap("history-top")

        yearPill.tap()
        let year = String(Calendar.current.component(.year, from: Date()))
        let yearOption = app.buttons[year]
        XCTAssertTrue(yearOption.waitForExistence(timeout: 3), "Year menu pill must open its menu")
        yearOption.tap()

        let reset = app.buttons["Reset filters"]
        XCTAssertTrue(reset.waitForExistence(timeout: 3))
        let earlier = app.buttons["Earlier"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 3))
        earlier.tap()
        XCTAssertEqual(app.buttons["Year"].value as? String, String((Int(year) ?? 0) - 1))
        app.buttons["Later"].tap()
        XCTAssertEqual(app.buttons["Year"].value as? String, year)
        snap("history-filtered")

        reset.tap()
        XCTAssertTrue(reset.waitForNonExistence(timeout: 3))
    }

    // MARK: - Search & Settings

    func testSearchShowsGroupedPagedResults() throws {
        app.tabBars.buttons["Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        snap("search-empty")
        field.tap()
        // A slow simulator can take a moment to hand the field the keyboard, and typing before then fails.
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        let firstTry = XCTNSPredicateExpectation(predicate: focused, object: field)
        if XCTWaiter.wait(for: [firstTry], timeout: 5) != .completed {
            field.tap()
            let secondTry = XCTNSPredicateExpectation(predicate: focused, object: field)
            XCTAssertEqual(XCTWaiter.wait(for: [secondTry], timeout: 10), .completed)
        }
        field.typeText("a")
        XCTAssertTrue(app.staticTexts["Artists"].waitForExistence(timeout: 5))
        snap("search-results")
    }

    func testSettingsRenders() throws {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        snap("settings-top")
    }

    // MARK: - Hit-target audit

    /// Uses the system accessibility audit to flag any control whose hit region is too small.
    func testHitRegionsOnMainScreens() throws {
        try auditHitRegions(screen: "Overview")
        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.buttons["Sort order"].waitForExistence(timeout: 5))
        try auditHitRegions(screen: "Library")
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.buttons["Year"].waitForExistence(timeout: 5))
        try auditHitRegions(screen: "History")
    }

    // MARK: - Helpers

    private func auditHitRegions(screen: String) throws {
        var findings: [String] = []
        try app.performAccessibilityAudit(for: [.hitRegion]) { issue in
            let element = issue.element
            let frame = element?.frame ?? .zero
            findings.append(
                "\(screen): \(issue.compactDescription) — \(element?.label ?? "?") [\(Int(frame.width))×\(Int(frame.height))]"
            )
            return true // Collected below so one run reports every offender.
        }
        let report = XCTAttachment(string: findings.isEmpty ? "No hit-region issues" : findings.joined(separator: "\n"))
        report.name = "hit-regions-\(screen)"
        report.lifetime = .keepAlways
        add(report)
        XCTAssertTrue(findings.isEmpty, "Hit regions under 44pt:\n" + findings.joined(separator: "\n"))
    }

    // MARK: - Library transfer

    /// Canned data stands in for the server and Apple Music, which a simulator cannot reach.
    func testLibraryTransferScreens() throws {
        app.terminate()
        app.launchArguments = ["-RewindDemoTransfer"]
        app.launch()
        enterDemoLibraryIfNeeded()
        app.tabBars.buttons["Settings"].tap()

        let copy = app.buttons["Copy Spotify Library"]
        scroll(to: copy)
        copy.tap()
        let find = app.buttons["Find my songs"]
        XCTAssertTrue(find.waitForExistence(timeout: 5))
        snap("transfer-start")
        find.tap()
        let add = app.buttons["Add to Apple Music"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        XCTAssertTrue(element(labelBeginsWith: "Unfindable Song").waitForExistence(timeout: 3))
        snap("transfer-matched")
        add.tap()
        XCTAssertTrue(app.buttons["Add again"].waitForExistence(timeout: 10))
        snap("transfer-done")
        app.navigationBars.buttons.firstMatch.tap()

        let send = app.buttons["Send Apple Music Library"]
        scroll(to: send)
        send.tap()
        let start = app.buttons["Send my library"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        snap("export-start")
        start.tap()
        XCTAssertTrue(element(labelBeginsWith: "Sent 2 songs, 1 album, 1 artist").waitForExistence(timeout: 10))
        snap("export-done")
    }

    private func enterDemoLibraryIfNeeded() {
        let demo = app.buttons["EXPLORE DEMO LIBRARY"]
        if demo.waitForExistence(timeout: 3) {
            demo.tap()
        }
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10), "App should land on the tab shell")
    }

    private func element(labelBeginsWith prefix: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", prefix))
            .firstMatch
    }

    private enum ScrollDirection { case up, down }

    /// Drags the content in short, momentum-free steps until `element` sits fully inside the
    /// area between the navigation bar and the tab bar. `isHittable` alone is not enough: it is
    /// also true for content sliding under the translucent bars, where a tap lands on the bar.
    private func scroll(to element: XCUIElement, direction: ScrollDirection = .up, maxDrags: Int = 30) {
        var drags = 0
        while !isComfortablyVisible(element) && drags < maxDrags {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: direction == .up ? 0.68 : 0.40))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: direction == .up ? 0.40 : 0.68))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.1)
            drags += 1
        }
        XCTAssertTrue(isComfortablyVisible(element), "Could not scroll to \(element)")
    }

    private func isComfortablyVisible(_ element: XCUIElement) -> Bool {
        guard element.exists, element.isHittable else { return false }
        let window = app.windows.firstMatch.frame
        let safe = CGRect(x: 0, y: 120, width: window.width, height: window.height - 120 - 110)
        let frame = element.frame
        // Tall elements (album tiles) only need their centre in the clear.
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
