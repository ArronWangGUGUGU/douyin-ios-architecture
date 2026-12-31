import XCTest

final class MediaCacheTests: XCTestCase {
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
        tap("读下一块")
        expect("回源 32 KiB")
        tap("读完本轮")
        expect("回源 288 KiB")
        tap("容纳三块")
        tap("读完本轮")
        expect("回源 96 KiB")
        expect("命中 6 次")
        capture()
        tap("容纳两块")
        app.switches.firstMatch.tap()
        tap("读完本轮")
        expect("回源 224 KiB")
        tap("清空磁盘缓存")
        expect("回源 0 KiB")
        print("LAB_FINISHED")
        sleep(2)
    }
}
