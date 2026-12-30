import XCTest

// FUTURE XCUITest target (not the app target). No direct callbacks or injected
// DragGesture.Value: these tests must drive UIKit/SwiftUI's actual recognizers.
final class TPTriggerEditorUITests: XCTestCase {
    private func center(_ app: XCUIApplication, _ right: Bool) -> Double {
        let text = app.staticTexts[right ? "tp.edge.fixture.right-center" : "tp.edge.fixture.left-center"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        return Double(text.label) ?? .nan
    }
    private func expect(_ app: XCUIApplication, _ right: Bool, _ expected: Double) {
        let text = app.staticTexts[right ? "tp.edge.fixture.right-center" : "tp.edge.fixture.left-center"]
        let predicate = NSPredicate { _, _ in
            guard let number = Double(text.label) else { return false }
            return abs(number - expected) < 0.025
        }
        expectation(for: predicate, evaluatedWith: text)
        waitForExpectations(timeout: 5)
    }
    private func moveGrip(_ app: XCUIApplication, right: Bool, direction: Int, flip: Bool) {
        // Existing label works on unmodified Run122 too; missing new identifiers
        // must never be the reason a baseline gesture test fails.
        let label = right ? "右侧触发范围" : "左侧触发范围"
        let bar = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", label)).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        let start = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let sign: CGFloat = flip ? -1 : 1
        let delta: CGVector
        switch direction {
        case 3: delta = CGVector(dx: 80 * sign, dy: 0)
        case 4: delta = CGVector(dx: -80 * sign, dy: 0)
        default: delta = CGVector(dx: 0, dy: -160 * sign)
        }
        // Timer republishes the observed Store every 100ms throughout this real
        // press/drag. Host origin is (37,83), not the named canvas origin.
        start.press(forDuration: 0.2, thenDragTo: start.withOffset(delta))
    }

    func testRealGripDragRepublishReleaseAndReopen() {
        continueAfterFailure = false
        for direction in [1, 3, 4] {
            for flip in [false, true] {
                let app = XCUIApplication()
                app.launchEnvironment = ["TP_EDGE_UI_FIXTURE": "1", "TP_EDGE_DIRECTION": "\(direction)",
                                         "TP_EDGE_FLIP": flip ? "1" : "0"]
                app.launch()
                XCTAssertEqual(center(app, false), 0.9, accuracy: 0.001)
                XCTAssertEqual(center(app, true), 0.85, accuracy: 0.001)
                moveGrip(app, right: false, direction: direction, flip: flip)
                expect(app, false, 0.65)
                XCTAssertEqual(center(app, true), 0.85, accuracy: 0.001)
                moveGrip(app, right: true, direction: direction, flip: flip)
                expect(app, true, 0.60)
                let reopen = app.buttons["tp.edge.fixture.reopen"]
                XCTAssertTrue(reopen.waitForExistence(timeout: 5)); reopen.tap()
                expect(app, false, 0.65); expect(app, true, 0.60)
                // An immediate second gesture catches reuse of a stale terminal
                // receipt after the first GestureState reset / SwiftUI rebuild.
                moveGrip(app, right: false, direction: direction, flip: flip)
                expect(app, false, 0.40)
                reopen.tap(); expect(app, false, 0.40); expect(app, true, 0.60)
                app.terminate()
            }
        }
    }
}
