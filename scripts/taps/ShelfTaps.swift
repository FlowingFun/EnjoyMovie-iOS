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

    private var shelf = "剧集"

    private func switchTo(_ title: String) {
        let tab = app.buttons["tab." + title].firstMatch
        touch(tab)
        XCTAssertTrue(tab.wait(for: \.isSelected, toEqual: true, timeout: 8))
        shelf = title
    }

    private func choose(_ label: String, y: CGFloat = 0.5) {
        let button = app.buttons[shelf + ".filter." + label].firstMatch
        touch(button, y: y)
        XCTAssertTrue(button.wait(for: \.isSelected, toEqual: true, timeout: 12), "Filter did not change: " + label)
        XCTAssertFalse(app.buttons["更多播放选项"].exists)
    }

    func testLandscape() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["LANDSCAPE_TEST"] = "1"
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        let mute = app.buttons["静音"].firstMatch
        XCTAssertTrue(mute.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1)
        capture("Landscape")
        touch(app.buttons["更多播放选项"].firstMatch)
        Thread.sleep(forTimeInterval: 1)
        capture("Options")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.36)).tap()
        XCUIDevice.shared.orientation = .landscapeRight
        Thread.sleep(forTimeInterval: 1)
        capture("Reverse")
    }

}
