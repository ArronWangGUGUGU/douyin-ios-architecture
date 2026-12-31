import XCTest

final class AdaptivePlaybackTests: XCTestCase {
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
        expect("25 帧连续")
        expect("余量充足")
        tap("原档重取")
        expect("预计卡顿")
        tap("降档重取")
        tap("余量 500")
        expect("预计卡顿 600 ms")
        capture()
        tap("错取下段")
        expect("拒绝接入")
        expect("实际 4,000 ms")
        tap("还原")
        expect("余量充足")
        print("LAB_FINISHED")
        sleep(2)
    }
}
