import XCTest

@MainActor final class ShelfTaps: XCTestCase {
    private let app = XCUIApplication()

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    // Send a coordinate tap through the entire stack, not an accessibility action
    // that could activate a control even when a neighboring image covers it.
    private func touch(_ button: XCUIElement, y: CGFloat = 0.5) {
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        let rect = button.frame
        let point = CGVector(dx: rect.midX, dy: rect.minY + y * rect.height)
        app.coordinate(withNormalizedOffset: .zero).withOffset(point).tap()
    }

    private func choose(_ label: String, y: CGFloat = 0.5) {
        let button = app.buttons["filter." + label].firstMatch
        touch(button, y: y)
        // Replacing an empty shelf with a grid can publish the new selection
        // one accessibility snapshot after the coordinate tap returns.
        XCTAssertTrue(button.wait(for: \.isSelected, toEqual: true, timeout: 12), "Filter did not change: " + label)
        XCTAssertFalse(app.buttons["更多播放选项"].exists)
    }

    func testShelfBoundaries() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["SHELF_TAPS"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["filter.国产"].waitForExistence(timeout: 20))
        // Wait for the portrait test pattern to fill the wide feature slot.
        Thread.sleep(forTimeInterval: 1)
        capture("Series")
        choose("国产")
        XCTAssertTrue(app.staticTexts["1 部"].waitForExistence(timeout: 8))
        capture("Domestic")
        for region in ["欧美", "日韩", "国产"] {
            choose("全部")
            choose(region, y: 0.82)
        }
        choose("全部")
        // The same x coordinate inside the card should still open the player.
        let region = app.buttons["filter.国产"].frame
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: region.midX, dy: region.maxY + 65)).tap()
        XCTAssertTrue(app.buttons["更多播放选项"].waitForExistence(timeout: 6))
        touch(app.buttons["返回"].firstMatch)
        touch(app.buttons["电影"].firstMatch)
        choose("剧情")
        choose("全部")
        choose("动作", y: 0.8)
        touch(app.buttons["我的收藏"].firstMatch)
        choose("剧集")
        XCTAssertTrue(app.buttons["我的收藏"].firstMatch.isSelected)
        choose("全部")
        XCTAssertTrue(app.staticTexts["4 部"].waitForExistence(timeout: 8))
        capture("Favorites")
        touch(app.buttons["历史"].firstMatch)
        touch(app.buttons["管理"].firstMatch)
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["更多播放选项"].exists)
        capture("History")
    }
}
