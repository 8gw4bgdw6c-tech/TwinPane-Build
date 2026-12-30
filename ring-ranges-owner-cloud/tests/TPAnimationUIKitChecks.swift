import UIKit
import SwiftUI
import QuartzCore

/// Call only with an empty, onscreen test stack. This observes production close
/// ownership and public UIKit drawing; it never launches or attaches to an App.
@MainActor enum TPAnimationUIKitChecks {
    enum Failure: Error { case assertion(String) }

    @MainActor private final class Frames: NSObject {
        private var link: CADisplayLink?
        private(set) var times: [CFTimeInterval] = []
        func start() {
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            self.link = link
            link.add(to: .main, forMode: .common)
        }
        @objc private func tick(_ link: CADisplayLink) { times.append(link.timestamp) }
        func stop() { link?.invalidate(); link = nil }
    }

    private final class FrameProbe: UIView {
        var assignments = 0
        override var frame: CGRect {
            get { super.frame }
            set { assignments += 1; super.frame = newValue }
        }
    }

    private static func checkLayoutReuse() throws {
        let size = CGSize(width: 200, height: 360)
        let canvas = TPNativeCanvasView(referenceSize: size, cornerRadius: 16)
        let child = FrameProbe(frame: .zero)
        let content = TPCardContent(child)
        content.mount(in: canvas, revision: content.revision)
        let initialWrites = child.assignments
        for _ in 0..<32 {
            canvas.updateContentSize(size, cornerRadius: 16)
            content.update(in: canvas, revision: content.revision)
        }
        guard child.assignments == initialWrites else {
            throw Failure.assertion("unchanged projected size repeatedly wrote the native child frame")
        }
        canvas.transform = CGAffineTransform(rotationAngle: .pi / 2)
        let center = canvas.center
        let resized = CGSize(width: 220, height: 420)
        canvas.updateContentSize(resized, cornerRadius: 20)
        content.update(in: canvas, revision: content.revision)
        guard canvas.bounds.size == resized, canvas.center == center, child.frame == canvas.bounds,
              canvas.layer.cornerRadius == 20 else {
            throw Failure.assertion("native resize did not preserve transformed center and real bounds")
        }
        print("TWINPANE_NATIVE_LAYOUT_REUSE_PASS unchangedWrites=0 resized=true actualUIKit=true realScene=false")
    }

    static func run(in stack: TPWindowStackController) async throws -> [String: Any] {
        try checkLayoutReuse()
        guard let canvas = stack.viewIfLoaded as? TPWindowStackView,
              let window = canvas.window, !stack.hasCardChildren else {
            throw Failure.assertion("animation fixture requires an empty mounted stack")
        }
        var checks = 0
        func check(_ value: Bool, _ message: String) throws {
            checks += 1
            if !value { throw Failure.assertion(message) }
        }
        let prefs = try TPWindowPreferences(customRatioEnabled: false, ratioWeight: 17,
            customDampingEnabled: false, damping: 1.1, fourEdges: false)
        let configuration = try TPRuntimeLaunchConfiguration.make(preferences: prefs,
            orientation: 1, screenBounds: window.screen.bounds, canvasBounds: canvas.bounds)
        let values = try TPWindowConfiguration(configuration)
        let native = UIButton(type: .system)
        native.setTitle("Fixture content", for: .normal)
        native.backgroundColor = .systemTeal
        let card = try TPCardViewController(contentView: native, configuration: configuration)
        try stack.addCard(card)
        defer {
            // Cleanup only the fixture's own card if an assertion stopped early.
            if card.parent === stack { stack.removeInvalidatedCard(card) }
        }
        canvas.layoutIfNeeded()
        card.view.layoutIfNeeded()
        for _ in 0..<20 {
            if native.window === window { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        try check(native.window === window, "fixture did not mount production content")
        let frames = Frames()
        frames.start()
        defer { frames.stop() }
        let start = CACurrentMediaTime()
        try check(try card.beginClosing(animation: TPReferenceStyle.homeClose) &&
                  TPCardViewController.closeFlightDuration == 0.28,
                  "first close was not accepted at the bounded reference-flight duration")
        let synchronousMillis = (CACurrentMediaTime() - start) * 1_000
        try check(card.parent == nil && !stack.hasCardChildren,
                  "close retained the Scene/card until animation completion")
        try check(native.window == nil, "retired native content remained in window")
        try check(!(try card.beginClosing(animation: TPReferenceStyle.homeClose)),
                  "same close was allowed to retire twice")
        let flights = canvas.subviews.filter { $0.accessibilityIdentifier == "TwinPane.closeFlight" }
        try check(flights.count == 1 && flights.allSatisfy { !$0.isUserInteractionEnabled && $0.accessibilityElementsHidden },
                  "closing visual can intercept interaction or accessibility")
        let point = CGPoint(x: values.initialFrame.midX, y: values.initialFrame.midY)
        try check(canvas.hitTest(point, with: nil) == nil, "close left an invisible input owner")
        try await Task.sleep(nanoseconds: 650_000_000)
        try check(!canvas.subviews.contains { $0.accessibilityIdentifier == "TwinPane.closeFlight" },
                  "closing visual leaked after completion")
        frames.stop()
        let gaps = zip(frames.times.dropFirst(), frames.times).map { ($0 - $1) * 1_000 }.sorted()
        let maxGap = gaps.last ?? 0
        let medianGap = gaps.isEmpty ? 0 : gaps[gaps.count / 2]
        // These are observations of a simulator fixture, not physical-device
        // frame-rate thresholds. Do not label them 120 Hz or hitch-free proof.
        guard checks == 8 else { throw Failure.assertion("animation assertion count changed") }
        return ["checks": checks, "closeRetiresSynchronously": true,
                "completionLeavesNoVisual": true,
                "displayCallbacks": frames.times.count,
                "observedMedianGapMillis": medianGap, "observedMaxGapMillis": maxGap,
                "closeSubmissionMillis": synchronousMillis,
                "reduceMotion": UIAccessibility.isReduceMotionEnabled,
                "systemTouch": false, "realScene": false, "physicalFrameRateValidated": false]
    }
}
