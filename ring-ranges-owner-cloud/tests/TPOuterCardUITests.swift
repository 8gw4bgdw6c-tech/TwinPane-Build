import XCTest

// Actual XCUIApplication input. Never call receiveGesture/resetGestureState,
// recognizer targets, checkHomeFullscreen or model action methods from these tests.
final class TPOuterCardUITests: XCTestCase {
    private func launch(scene: Bool = false, radius: Int = 36, handle: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = ["TP_CARD_UI_FIXTURE": "1", "TP_CARD_SCENE": scene ? "1" : "0",
                                 "TP_CARD_HANDLE": handle ? "1" : "0", "TP_CARD_RADIUS": "\(radius)"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tp.card.fixture.state"].waitForExistence(timeout: 10))
        wait(app) { $0["w", default: 0] > 100 }
        return app
    }
    private func state(_ app: XCUIApplication) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: app.staticTexts["tp.card.fixture.state"].label.split(separator: ";").compactMap {
            let pair = $0.split(separator: "=", maxSplits: 1)
            guard pair.count == 2, let n = Double(pair[1]) else { return nil }
            return (String(pair[0]), n)
        })
    }
    private func wait(_ app: XCUIApplication, _ predicate: @escaping ([String: Double]) -> Bool) {
        expectation(for: NSPredicate { _, _ in
            let sample = self.state(app)
            print("TWINPANE_XCUI_SAMPLE \(sample)")
            return predicate(sample)
        }, evaluatedWith: app)
        waitForExpectations(timeout: 8)
    }
    private func frame(_ app: XCUIApplication) -> CGRect {
        let s = state(app)
        return CGRect(x: s["x", default: 0], y: s["y", default: 0], width: s["w", default: 0], height: s["h", default: 0])
    }
    private func coordinate(_ app: XCUIApplication, _ point: CGPoint) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
    }
    private func drag(_ app: XCUIApplication, _ start: CGPoint, _ delta: CGVector, hold: TimeInterval = 0.05, speed: XCUIGestureVelocity = .slow) {
        let source = coordinate(app, start)
        source.press(forDuration: hold, thenDragTo: source.withOffset(delta), withVelocity: speed, thenHoldForDuration: 0)
    }

    // A requested XCUITest speed is not SwiftUI's predicted release delta.
    private func flickHome(_ app: XCUIApplication, frame: CGRect, down: Bool, swipeFromHandle: Bool = false) {
        let start = CGPoint(x: frame.midX, y: frame.maxY + 14)
        XCTAssertEqual(state(app)["homeEnd"], 0, "A previous drag release was already recorded")
        let speed = XCUIGestureVelocity(rawValue: 2500)
        let dy: CGFloat = down ? 340 : -340
        XCTAssertTrue(app.frame.insetBy(dx: 14, dy: 14).contains(start))
        XCTAssertTrue(app.frame.insetBy(dx: 14, dy: 14).contains(CGPoint(x: start.x, y: start.y + dy)))
        if swipeFromHandle { XCTAssertFalse(down) }
        // Use the no-dwell stroke for both Scene-backed flicks. Read the actual prediction below.
        drag(app, start, CGVector(dx: 0, dy: dy), hold: (down || swipeFromHandle) ? 0 : 0.05, speed: speed)
        wait(app) { $0["homeEnd"] == 1 }
        let end = state(app)
        guard end["accepted"] == 1, end["sameEnd"] == 1, end["isHome"] == 1,
              let x = end["predX"], let y = end["predY"], x.isFinite, y.isFinite else {
            XCTFail("Missing exact Home release: \(end)"); return
        }
        XCTAssertGreaterThan(down ? y : -y, 200, "Insufficient release prediction: \(end)")
        XCTAssertLessThan(abs(x), 2 * abs(y))
    }

    func testNativePassThroughAndConsecutiveOuterGestures() {
        continueAfterFailure = false
        let app = launch()
        let button = app.buttons["tp.card.fixture.native-button"]
        XCTAssertTrue(button.waitForExistence(timeout: 5)); button.tap()
        wait(app) { $0["click"] == 1 }
        let initial = frame(app)
        let sides = app.buttons["tp.card.fixture.toggle-sides"]
        sides.tap(); wait(app) { $0["four"] == 0 }
        // No accessibility retargeting of this tap. Native button spans the center.
        coordinate(app, CGPoint(x: initial.midX, y: initial.midY)).tap()
        wait(app) { $0["click"] == 2 && $0["four"] == 0 }
        sides.tap(); wait(app) { $0["four"] == 1 }
        // Top edge outside rounded native content, deliberately not center/Home.
        for _ in 0..<2 {
            let before = frame(app)
            drag(app, CGPoint(x: before.minX + before.width * 0.22, y: before.minY - 14), CGVector(dx: 24, dy: 18))
            wait(app) { abs($0["x", default: 0] - Double(before.minX)) > 8 }
            XCTAssertEqual(frame(app).width, before.width, accuracy: 2)
        }
        XCTAssertGreaterThan(frame(app).minX - initial.minX, 20)
        // Application scroll still reaches its UIScrollView, not the outer ring.
        let beforeScroll = frame(app)
        drag(app, CGPoint(x: beforeScroll.midX, y: beforeScroll.minY + beforeScroll.height * 0.8), CGVector(dx: 0, dy: -80))
        wait(app) { $0["scroll", default: 0] > 20 }
        XCTAssertEqual(frame(app).minX, beforeScroll.minX, accuracy: 2)
        XCTAssertEqual(frame(app).width, beforeScroll.width, accuracy: 2)
        // Actual settings publication must disable then re-enable side admission.
        let toggle = app.buttons["tp.card.fixture.toggle-sides"]
        toggle.tap(); wait(app) { $0["four"] == 0 }
        let disabled = frame(app)
        drag(app, CGPoint(x: disabled.minX - 14, y: disabled.midY + disabled.height * 0.25), CGVector(dx: 30, dy: 0))
        XCTAssertEqual(frame(app).minX, disabled.minX, accuracy: 2)
        toggle.tap(); wait(app) { $0["four"] == 1 }
        let enabled = frame(app)
        drag(app, CGPoint(x: enabled.minX - 14, y: enabled.midY + enabled.height * 0.25), CGVector(dx: -25, dy: 10))
        wait(app) { abs($0["x", default: 0] - Double(enabled.minX)) > 8 }
        // The last side drag cannot resize this non-Scene fixture. Start the
        // next drag inside its layout rectangle but outside its rounded canvas.
        let beforeCutout = frame(app)
        let inset = beforeCutout.width / 300 * 36 * 0.15
        let cutout = CGPoint(x: beforeCutout.minX + inset, y: beforeCutout.minY + inset)
        XCTAssertTrue(beforeCutout.contains(cutout))
        drag(app, cutout, CGVector(dx: -30, dy: -35))
        wait(app) { sample in
            guard let width = sample["w"] else { return false }
            return width > Double(beforeCutout.width) + 6 && sample["inRect"] == 1 &&
                sample["resolvedEdge"] == 1 && sample["band"] == 1 &&
                sample["homeEnd"] == 1 && sample["accepted"] == 1 && sample["isHome"] == 0
        }
        print("TWINPANE_CUTOUT_DRAG_PASS")
        app.terminate()
    }

    func testFourCornersAndEdgeLongPressScale() {
        continueAfterFailure = false
        // Fresh card per corner; physical drags then a second drag on the same
        // surface distinguish an uncleared reset receipt from first-hit geometry.
        for corner in 0..<4 {
            let app = launch(radius: corner.isMultiple(of: 2) ? 24 : 60)
            let old = frame(app)
            let left = corner == 0 || corner == 3
            let top = corner < 2
            let point = CGPoint(x: left ? old.minX - 5 : old.maxX + 5, y: top ? old.minY - 5 : old.maxY + 5)
            drag(app, point, CGVector(dx: left ? -30 : 30, dy: top ? -35 : 35))
            wait(app) { abs($0["w", default: 0] - Double(old.width)) > 6 }
            let resized = frame(app)
            // A stationary long press followed by drag takes the production
            // edge-scale branch, not a fabricated long-press callback.
            drag(app, CGPoint(x: resized.maxX - resized.width * 0.22, y: resized.minY - 14), CGVector(dx: 0, dy: -45), hold: 0.7)
            wait(app) { abs($0["w", default: 0] - Double(resized.width)) > 4 }
            app.terminate()
        }
    }

    func testHomeMinimizeRestoreThenClose() {
        continueAfterFailure = false
        let app = launch()
        let f = frame(app)
        let home = coordinate(app, CGPoint(x: f.midX, y: f.maxY + 14))
        home.tap()
        let right = Double(app.frame.maxX)
        wait(app) { sample in
            guard sample["mini"] == 1, let x = sample["x"], let w = sample["w"], let h = sample["h"] else { return false }
            return abs(x + w - right) <= 1 && abs(w - 54) <= 1 && abs(h - 75.6) <= 1
        }
        let mini = frame(app)
        XCTAssertEqual(mini.maxX, app.frame.maxX, accuracy: 1)
        XCTAssertEqual(mini.width, 300 * 0.18, accuracy: 1)
        XCTAssertEqual(mini.height, 420 * 0.18, accuracy: 1)
        drag(app, CGPoint(x: mini.midX, y: mini.midY), CGVector(dx: 0, dy: -25))
        wait(app) { abs($0["y", default: 0] - Double(mini.minY)) > 4 }
        let moved = frame(app)
        coordinate(app, CGPoint(x: moved.midX, y: moved.midY)).tap()
        wait(app) { $0["mini"] == 0 && abs($0["w", default: 0] - Double(f.width)) < 1 &&
            abs($0["y", default: 0] - Double(f.minY)) < 1 }
        let normal = frame(app)
        flickHome(app, frame: normal, down: false)
        wait(app) { $0["retired"] == 1 }
        app.terminate()
    }

    func testHandleFlickClosesRestoresAndRecallsHome() {
        continueAfterFailure = false
        let app = launch(scene: true, handle: true)
        let original = frame(app)
        let initial = state(app)
        guard let x = initial["gripX"], let y = initial["gripY"], x > Double(app.frame.midX) else {
            XCTFail("Missing real right handle: \(initial)"); return
        }
        let edge = CGPoint(x: x, y: y)
        for hidden in [true, false] {
            drag(app, edge, CGVector(dx: -84, dy: 0), hold: 0.02, speed: .fast)
            wait(app) { $0["withdrawn"] == (hidden ? 1 : 0) && $0["retired"] == 0 && $0["same"] == 1 &&
                $0["inputOff"] == (hidden ? 1 : 0) && $0["full"] == 0 }
        }
        wait(app) { abs($0["w", default: 0] - Double(original.width)) < 1 }
        let restored = frame(app)
        flickHome(app, frame: restored, down: false, swipeFromHandle: true)
        wait(app) { $0["withdrawn"] == 1 && $0["inputOff"] == 1 && $0["retired"] == 0 &&
            $0["same"] == 1 && $0["full"] == 0 }
        drag(app, edge, CGVector(dx: -84, dy: 0), hold: 0.02, speed: .fast)
        wait(app) { $0["withdrawn"] == 0 && $0["retired"] == 0 && $0["same"] == 1 && $0["inputOff"] == 0 &&
            abs($0["w", default: 0] - Double(original.width)) < 1 && $0["full"] == 0 }
        app.terminate()
    }

    func testHomeFullscreenUsesExactSceneReply() {
        continueAfterFailure = false
        let app = launch(scene: true)
        let f = frame(app)
        flickHome(app, frame: f, down: true)
        wait(app) { $0["full"] == 1 && $0["retired"] == 1 }
        app.terminate()
    }
}
