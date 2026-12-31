import XCTest

final class AVSyncTests: XCTestCase {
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
        expect("40 帧已解码")
        expect("落后 200 ms")
        expect("跳过 5 帧")
        tap("500 ms")
        expect("落后 500 ms")
        capture()
        app.switches.firstMatch.tap()
        expect("跳过 0 帧")
        expect("主时钟 400 ms")
        tap("前一帧")
        expect("设备 883 ms")
        tap("回放")
        expect("设备 1,483 ms")
        print("LAB_FINISHED")
        sleep(2)
    }
}
