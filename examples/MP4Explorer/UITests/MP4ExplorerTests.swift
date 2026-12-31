import XCTest

final class MP4ExplorerTests: XCTestCase {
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
        expect("45,547 B")
        expect("前缀含完整索引")
        tap("模拟尾置索引")
        expect("缺少索引")
        expect("[48, 45,595)")
        capture()
        tap("115")
        expect("块 2")
        tap("207")
        expect("块 3")
        tap("原文件")
        expect("前缀含完整索引")
        print("LAB_FINISHED")
        sleep(2)
    }
}
