import XCTest

final class PlayerPoolTests: XCTestCase {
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
        expect("A 在前台")
        tap("用 C 替换 B")
        expect("P2  ·  C 候选")
        tap("让 C 接管前台")
        expect("原播放项已接管")
        tap("触发 B 的迟到释放")
        expect("拒绝旧租约")
        capture()
        tap("只看槽位")
        tap("用 C 替换 B")
        tap("让 C 接管前台")
        tap("触发 B 的迟到释放")
        expect("误释放了 C")
        tap("重新绑定 A 和 B")
        expect("A 在前台")
        print("LAB_FINISHED")
        sleep(2)
    }
}
