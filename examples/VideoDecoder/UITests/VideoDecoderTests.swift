import XCTest

final class VideoDecoderTests: XCTestCase {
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
        expect("输入就绪")
        tap("解一包")
        expect("提交 1 / 225")
        tap("读到末尾")
        expect("已取出 223 帧")
        capture()
        tap("排空尾帧")
        expect("已取出 225 帧")
        expect("时间戳连续")
        tap("重新读片")
        expect("提交 0 / 225")
        print("LAB_FINISHED")
        sleep(2)
    }
}
