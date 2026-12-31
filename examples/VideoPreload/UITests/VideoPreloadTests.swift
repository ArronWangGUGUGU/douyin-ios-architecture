import XCTest

final class VideoPreloadTests: XCTestCase {
    @MainActor func testExperiment() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        func tap(_ label: String) {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8), label)
            button.tap()
        }
        func expect(_ text: String) {
            let query = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text))
            XCTAssertTrue(query.firstMatch.waitForExistence(timeout: 15), text)
        }
        func capture() {
            print("LAB_CAPTURE")
            sleep(3)
        }
        print("LAB_STARTED")
        sleep(2)
        tap("准备候选")
        expect("预热成功")
        expect("可显示")
        capture()
        tap("接管播放")
        expect("沿用原项")
        expect("播放已推进")
        tap("仅预载文件")
        tap("准备候选")
        expect("只复制了文件")
        expect("尚无播放项")
        tap("接管播放")
        expect("接管时新建")
        expect("播放已推进")
        tap("按需")
        tap("准备候选")
        expect("尚未复制")
        tap("接管播放")
        expect("播放已推进")
        tap("重置")
        expect("等待首帧")
        print("LAB_FINISHED")
        sleep(2)
    }
}
