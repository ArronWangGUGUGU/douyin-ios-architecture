import XCTest

final class DecodeConcurrencyTests: XCTestCase {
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
            XCTAssertTrue(query.firstMatch.waitForExistence(timeout: 60), text)
        }
        func capture() {
            print("LAB_CAPTURE")
            sleep(3)
        }
        print("LAB_STARTED")
        sleep(2)
        tap("运行三组对照")
        expect("每组校验 675 帧")
        capture()
        tap("两路")
        tap("运行三组对照")
        expect("每组校验 450 帧")
        print("LAB_FINISHED")
        sleep(2)
    }
}
