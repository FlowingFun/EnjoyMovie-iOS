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
        guard button.waitForExistence(timeout: 8) else {
            return XCTFail("Missing button: \(button)")
        }
        // During a geometry update XCTest can expose the landscape controls
        // in the previous orientation's coordinate space (including negative y).
        let deadline = Date().addingTimeInterval(12)
        var previous = CGRect.null
        repeat {
            let rect = button.frame
            let point = CGPoint(x: rect.midX, y: rect.minY + y * rect.height)
            if !rect.isEmpty && app.frame.contains(point) && rect == previous {
                app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: point.x, dy: point.y)).tap()
                return
            }
            previous = rect
            Thread.sleep(forTimeInterval: 0.15)
        } while Date() < deadline
        XCTFail("Unstable or off-screen target: \(button), frame: \(previous), app: \(app.frame)")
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
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let enter = app.buttons["全屏"].firstMatch
        let exit = app.buttons["退出全屏"].firstMatch
        let back = app.buttons["返回"].firstMatch
        XCTAssertTrue(enter.waitForExistence(timeout: 20))
        capture("Inline")
        touch(enter)
        let mute = app.buttons["静音"].firstMatch
        XCTAssertTrue(mute.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1)
        let timeline = app.descendants(matching: .any)["播放进度"].firstMatch
        let initial = timeline.value as? String
        XCTAssertTrue(exit.waitForExistence(timeout: 6))
        XCTAssertGreaterThan(exit.frame.midX, 500)
        capture("Landscape")
        touch(back)
        XCTAssertTrue(enter.waitForExistence(timeout: 8))
        XCTAssertLessThan(enter.frame.midX, 500)
        capture("BackExit")
        touch(enter)
        XCTAssertTrue(mute.waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 1)
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 1)
        let blank = app.coordinate(withNormalizedOffset: CGVector(dx: 0.23, dy: 0.38))
        blank.tap()
        XCTAssertTrue(mute.waitForNonExistence(timeout: 6))
        capture("Clean")
        app.pinch(withScale: 1.6, velocity: 1.5)
        Thread.sleep(forTimeInterval: 1)
        capture("Filled")
        blank.tap()
        let menu = app.buttons["更多播放选项"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 6))
        XCTAssertEqual(menu.value as? String, "铺满屏幕")
        app.pinch(withScale: 0.5, velocity: -1.5)
        Thread.sleep(forTimeInterval: 1)
        capture("Restored")
        XCTAssertEqual(menu.value as? String, "完整画面")
        XCTAssertEqual(timeline.value as? String, initial)
        XCTAssertTrue(mute.waitForExistence(timeout: 6))
        touch(app.buttons["更多播放选项"].firstMatch)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.buttons["画面比例"].waitForExistence(timeout: 8))
        capture("Options")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.36)).tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .landscapeRight
        Thread.sleep(forTimeInterval: 1)
        capture("Reverse")
        touch(exit)
        XCTAssertTrue(enter.waitForExistence(timeout: 8))
        XCTAssertLessThan(enter.frame.midX, 500)
        XCTAssertEqual(timeline.value as? String, initial)
        capture("ButtonExit")
        touch(back)
        XCTAssertTrue(enter.waitForNonExistence(timeout: 8))
    }

    func testPlayerControls() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["PLAYER_TEST"] = "1"
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launch()
        let pause = app.buttons["暂停"].firstMatch
        let play = app.buttons["播放"].firstMatch
        let progress = app.descendants(matching: .any)["播放进度"].firstMatch
        func clock() -> Int {
            let value = (progress.value as? String) ?? ""
            let time = value.prefix(while: { $0 != " " }).split(separator: ":").compactMap { Int($0) }
            XCTAssertGreaterThanOrEqual(time.count, 2, value)
            return time.reduce(0) { $0 * 60 + $1 }
        }
        func checkPause(_ name: String) {
            // Cold AVPlayer and the simulator accessibility service can take
            // longer than the subsequent transitions on shared macOS runners.
            XCTAssertTrue(pause.waitForExistence(timeout: name == "PauseInline" ? 60 : 20))
            // Let the live letterboxed grid produce several independent frames.
            if name == "PauseFull" { Thread.sleep(forTimeInterval: 4) }
            touch(pause)
            XCTAssertTrue(play.waitForExistence(timeout: 8))
            let frozen = clock()
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertEqual(clock(), frozen)
            capture(name)
            touch(play, y: 0.78)
            XCTAssertTrue(pause.waitForExistence(timeout: 8))
            Thread.sleep(forTimeInterval: 2)
            XCTAssertGreaterThan(clock(), frozen)
        }
        checkPause("PauseInline")
        touch(pause)
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        let more = app.buttons["更多播放选项"].firstMatch
        touch(more)
        XCTAssertTrue(app.buttons["播放速度"].waitForExistence(timeout: 8))
        capture("InlineOptions")
        touch(app.buttons["播放速度"].firstMatch)
        touch(app.buttons["1.25×"].firstMatch)
        touch(more)
        XCTAssertTrue(app.buttons["播放速度"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["播放速度"].firstMatch.value as? String, "1.25×")
        touch(app.buttons["播放速度"].firstMatch)
        XCTAssertTrue(app.buttons["1×"].waitForExistence(timeout: 8))
        capture("Rates")
        touch(app.buttons["1×"].firstMatch)
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        let start = clock()
        touch(app.buttons["快进 10 秒"].firstMatch)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertGreaterThan(clock(), start + 6)
        touch(app.buttons["后退 10 秒"].firstMatch)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThanOrEqual(abs(clock() - start), 4)
        touch(app.buttons["影院模式"].firstMatch)
        touch(app.buttons["退出影院模式"].firstMatch)
        touch(app.buttons["全屏"].firstMatch)
        touch(app.buttons["静音"].firstMatch)
        touch(app.buttons["取消静音"].firstMatch)
        touch(play)
        checkPause("PauseFull")
        touch(pause, y: 0.22)
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        touch(app.buttons["更多播放选项"].firstMatch)
        touch(app.buttons["锁定屏幕"].firstMatch)
        touch(app.buttons["解锁"].firstMatch)
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        touch(app.buttons["退出全屏"].firstMatch)
        XCTAssertTrue(app.buttons["全屏"].firstMatch.waitForExistence(timeout: 8))
        let third = app.buttons["第3集"].firstMatch
        touch(third)
        XCTAssertTrue(third.wait(for: \.isSelected, toEqual: true, timeout: 8))
        touch(pause)
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        touch(app.buttons["下一集"].firstMatch)
        XCTAssertTrue(app.buttons["第4集"].firstMatch.wait(for: \.isSelected, toEqual: true, timeout: 8))
        touch(app.buttons["返回"].firstMatch)
    }

    func testShelfBoundaries() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["SHELF_TAPS"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["剧集.filter.国产"].waitForExistence(timeout: 20))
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
        let region = app.buttons["剧集.filter.国产"].frame
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: region.midX, dy: region.maxY + 65)).tap()
        XCTAssertTrue(app.buttons["更多播放选项"].waitForExistence(timeout: 6))
        touch(app.buttons["返回"].firstMatch)
        switchTo("电影")
        choose("剧情")
        choose("全部")
        choose("动作", y: 0.8)
        switchTo("我的收藏")
        choose("剧集")
        XCTAssertTrue(app.buttons["tab.我的收藏"].firstMatch.isSelected)
        choose("全部")
        XCTAssertTrue(app.staticTexts["4 部"].waitForExistence(timeout: 8))
        capture("Favorites")
        switchTo("历史")
        capture("HistoryFilters")
        touch(app.buttons["管理"].firstMatch)
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["更多播放选项"].exists)
        capture("History")
        let search = app.buttons["tab.搜索"].firstMatch
        touch(search)
        let field = app.textFields.firstMatch
        let dismiss = app.buttons["收起键盘"].firstMatch
        touch(field)
        XCTAssertTrue(dismiss.waitForExistence(timeout: 8))
        field.typeText("test")
        capture("Typing")
        touch(dismiss)
        XCTAssertTrue(dismiss.waitForNonExistence(timeout: 8))
        XCTAssertEqual(field.value as? String, "test")
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        capture("Dismissed")
        touch(field)
        XCTAssertTrue(dismiss.waitForExistence(timeout: 8))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.18)).tap()
        XCTAssertTrue(dismiss.waitForNonExistence(timeout: 8))
        XCTAssertEqual(field.value as? String, "test")
    }
}
