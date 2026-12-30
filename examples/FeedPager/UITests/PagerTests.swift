import XCTest

final class PagerTests: XCTestCase {
    @MainActor
    func testPagingAndReuse() {
        let app = XCUIApplication()
        app.launchArguments = ["-pager-debug"]
        app.launch()
        let state = app.staticTexts["state"]
        let window = app.staticTexts["window"]
        let history = app.staticTexts["history"]
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        func expect(_ id: String, _ mapping: String) {
            print("TRACE", id, window.label, history.label.replacingOccurrences(of: "\n", with: " | "))
            XCTAssertEqual(state.label, "确认 \(id)    露出 –    预计 –")
            XCTAssertEqual(window.label, mapping)
            XCTAssertTrue(app.staticTexts[id].isHittable)
        }
        expect("A", "A#1  B#2   峰值 2")
        scroll.swipeUp()
        expect("B", "A#1  B#2  C#3   峰值 3")

        // 拖出不到半屏后慢速松手，观察回弹是否保持 B。
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.43))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
        expect("B", "A#1  B#2  C#3   峰值 3")
        XCTAssertTrue(history.label.contains("露出 C"))
        XCTAssertTrue(history.label.contains("松手预计 B"))
        XCTAssertTrue(history.label.contains("保持 B"))

        scroll.swipeUp()
        expect("C", "B#2  C#3  D#4   峰值 4")
        XCTAssertTrue(history.label.contains("松手预计 C · 可预备"))
        scroll.swipeUp()
        expect("D", "C#3  D#4  E#1   峰值 4")
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "D-reuse"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        scroll.swipeDown()
        expect("C", "B#2  C#3  D#4   峰值 4")
    }

    @MainActor
    func testEdgesAndSizeChange() {
        let app = XCUIApplication()
        app.launchArguments = ["-pager-debug"]
        app.launch()
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        scroll.swipeDown()
        XCTAssertEqual(app.staticTexts["window"].label, "A#1  B#2   峰值 2")
        for id in ["B", "C", "D", "E", "F", "G", "H"] {
            scroll.swipeUp()
            XCTAssertTrue(app.staticTexts[id].isHittable)
        }
        scroll.swipeUp()
        XCTAssertEqual(app.staticTexts["state"].label, "确认 H    露出 –    预计 –")
        XCTAssertEqual(app.staticTexts["window"].label, "G#3  H#4   峰值 3")
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        // 设备方向通知可能早于转场结束，等到视口完成横屏布局再读尺寸。
        let landscape = NSPredicate { element, _ in
            guard let frame = (element as? XCUIElement)?.frame else { return false }
            return frame.width > frame.height && abs(frame.minY) < 1
        }
        let rotated = XCTNSPredicateExpectation(predicate: landscape, object: scroll)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
        let size = scroll.frame.size
        XCTAssertGreaterThan(size.width, size.height)
        XCTAssertTrue(app.staticTexts["H"].isHittable)
        scroll.swipeDown()
        XCTAssertTrue(app.staticTexts["G"].isHittable)
        XCTAssertEqual(app.staticTexts["state"].label, "确认 G    露出 –    预计 –")
    }

    @MainActor
    func testHomeVideoFeed() {
        let app = XCUIApplication()
        app.launch()
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["state"].exists)
        let author = app.staticTexts["9701049"]
        XCTAssertTrue(author.isHittable)
        let progress = app.progressIndicators["playback"].firstMatch
        func expectPlaying() {
            let before = progress.value as? String
            XCTAssertNotNil(before)
            let changed = NSPredicate(format: "value != %@", before ?? "")
            let wait = XCTNSPredicateExpectation(predicate: changed, object: progress)
            XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 4), .completed)
        }
        expectPlaying()
        let center = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45))
        center.tap()
        XCTAssertTrue(app.images["paused"].waitForExistence(timeout: 2))
        center.tap()
        expectPlaying()
        center.doubleTap()
        let like = app.buttons["点赞"].firstMatch
        XCTAssertEqual(like.value as? String, "已赞")
        app.buttons["收藏"].firstMatch.tap()
        app.buttons["关注作者"].firstMatch.tap()
        scroll.swipeUp()
        XCTAssertTrue(app.staticTexts["5534171"].isHittable)
        expectPlaying()
        scroll.swipeUp()
        XCTAssertTrue(app.staticTexts["3942468"].isHittable)
        scroll.swipeDown()
        scroll.swipeDown()
        XCTAssertTrue(author.isHittable)
        XCTAssertEqual(like.value as? String, "已赞")
        XCTAssertEqual(app.buttons["收藏"].firstMatch.value as? String, "已收藏")
        app.buttons["关注"].tap()
        XCTAssertTrue(author.isHittable)
        app.buttons["美食"].tap()
        XCTAssertTrue(app.staticTexts["20270648"].isHittable)
        app.buttons["首页"].tap()
        XCTAssertTrue(author.isHittable)
    }

    @MainActor
    func testRangeAndPreload() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["菜单"].tap()
        app.buttons["01  网络分段取数"].tap()
        let stats = app.staticTexts["labStats"]
        let phase = app.staticTexts["labPhase"]
        let range = app.staticTexts["labRange"]
        func waitFor(_ element: XCUIElement, _ text: String) {
            let condition = NSPredicate(format: "label CONTAINS %@", text)
            let expectation = XCTNSPredicateExpectation(predicate: condition, object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed, text)
        }
        func snapshot(_ name: String) {
            print("LABTRACE", name, stats.label, range.label)
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.name = name
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
        waitFor(phase, "按需读取")
        waitFor(range, "206")
        waitFor(stats, " ms")
        XCTAssertTrue(stats.label.contains("下一条 0 KiB"))
        app.buttons["下一条"].tap()
        waitFor(stats, " ms")
        XCTAssertTrue(stats.label.contains("读到预载 0 KiB"))
        XCTAssertTrue(stats.label.contains("预载读出 0 · 新收 "))
        XCTAssertFalse(stats.label.contains("新收 0 KiB"))
        snapshot("RangeCold")
        app.buttons["上一条"].tap()
        app.buttons["02   预载下一条"].tap()
        waitFor(phase, "下一条已就绪")
        XCTAssertTrue(stats.label.contains("下一条 384 KiB"))
        snapshot("PreloadReady")
        app.images["labVideo"].swipeUp()
        waitFor(app.staticTexts["labTitle"], "2 / 8")
        waitFor(stats, " ms")
        waitFor(stats, "读到预载 384 KiB")
        XCTAssertTrue(stats.label.contains("预载读出 384 · 新收 0 KiB"))
        snapshot("PreloadHit")
        app.buttons["冷启动"].tap()
        waitFor(stats, " ms")
        XCTAssertTrue(stats.label.contains("读到预载 0 KiB"))
        snapshot("ColdRestart")
        app.buttons["每段 +160 ms"].tap()
        app.buttons["下一条"].tap()
        app.buttons["上一条"].tap()
        waitFor(app.staticTexts["labTitle"], "2 / 8")
        waitFor(stats, " ms")
        XCTAssertTrue(stats.label.contains("读到预载 0 KiB"))
        snapshot("SlowReturn")
        app.buttons["关闭实验"].tap()
        XCTAssertTrue(app.buttons["菜单"].waitForExistence(timeout: 4))
    }

    func testPreRenderHandoff() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["菜单"].tap()
        app.buttons["03  视频预渲染"].tap()
        let phase = app.staticTexts["labPhase"]
        let stats = app.staticTexts["labStats"]
        func waitFor(_ element: XCUIElement, _ text: String) {
            let condition = NSPredicate(format: "label CONTAINS %@", text)
            let expectation = XCTNSPredicateExpectation(predicate: condition, object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 18), .completed, text)
        }
        func capture(_ name: String) {
            print("RENDERTRACE", name, phase.label, stats.label)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        waitFor(phase, "下一条 #2 首帧已就绪")
        XCTAssertTrue(stats.label.contains("当前 #1"))
        XCTAssertTrue(stats.label.contains("下一条 384 KiB"))
        capture("RenderReady")
        app.images["labVideo"].swipeUp()
        waitFor(app.staticTexts["labTitle"], "2 / 8")
        waitFor(stats, "首帧提前")
        waitFor(stats, " ms\n读到预载")
        XCTAssertTrue(stats.label.contains("当前 #2"))
        XCTAssertTrue(stats.label.contains("新收 0 KiB"))
        XCTAssertFalse(stats.label.contains("预载读出 0 ·"))
        capture("RenderHit")
        waitFor(phase, "下一条 #3 首帧已就绪")
        app.buttons["上一条"].tap()
        waitFor(app.staticTexts["labTitle"], "1 / 8")
        waitFor(stats, "首帧就绪")
        XCTAssertFalse(stats.label.contains("当前 #3"))
        XCTAssertTrue(stats.label.contains("预载读出 0 ·"))
        capture("RenderBack")
        app.buttons["02   预载下一条"].tap()
        waitFor(phase, "下一条已就绪")
        app.buttons["下一条"].tap()
        waitFor(stats, "首帧就绪")
        waitFor(stats, " ms\n读到预载")
        XCTAssertTrue(stats.label.contains("预载读出 384 · 新收 0 KiB"))
        capture("RenderBytesOnly")
        app.buttons["关闭实验"].tap()
        XCTAssertTrue(app.buttons["菜单"].waitForExistence(timeout: 4))
    }
}
