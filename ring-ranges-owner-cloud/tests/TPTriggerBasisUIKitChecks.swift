import UIKit
import SwiftUI

// FUTURE SIMULATOR: actual production host gate + UIKit conversion/hitTest.
// No physical UITouch / SpringBoard admission is asserted by this check.
@MainActor
enum TPTriggerBasisUIKitChecks {
    // Model an unrelated gesture-window tree. No system event is synthesized.
    private final class QuickPan: UIPanGestureRecognizer {
        override func velocity(in view: UIView?) -> CGPoint { CGPoint(x: 0, y: -501) }
    }
    private final class WindowSample: UITouch {
        var source: UIWindow?
        var sample = CGPoint.zero
        var requested: UIView?
        override var window: UIWindow? { source }
        weak var leaf: UIView?
        var samplePhase: UITouch.Phase = .began
        override var phase: UITouch.Phase { samplePhase }
        override var tapCount: Int { 1 }
        override var view: UIView? { leaf ?? source }
        override func location(in view: UIView?) -> CGPoint {
            requested = view
            return sample
        }
    }

    // Cross-window contact fixture on the real borrowed stack. Never treats
    // a local XCTest drag or a static hit-test as SpringBoard dispatch.
    static func cardRoute(in carrier: UIWindow, canvas: TPWindowStackView, ring: TPRuntimeRingController) async throws {
        guard let stack = ring.parent as? TPWindowStackController, let scene = carrier.windowScene else {
            throw RingOwnedChecks.Failure.assertion("No card route fixture stack")
        }
        let prefs = try TPWindowPreferences(customRatioEnabled: true, ratioWeight: 17,
            customDampingEnabled: false, damping: 1, fourEdges: true, singleTapMinimize: true)
        let config = try TPRuntimeLaunchConfiguration.make(preferences: prefs, orientation: 1,
            screenBounds: scene.screen.bounds, canvasBounds: canvas.bounds)
        let app = TPSettingsApplication(image: nil, title: "Fixture", bundleID: "test.pan",
            isSystem: false, isCustom: false, isEnabled: false, connection: .connected)
        let card = try TPCardViewController(checkingApplication: app, configuration: config, asIcon: false)
        try stack.addCard(card)
        let source = UIWindow(windowScene: scene)
        source.frame = carrier.frame
        source.bounds.origin.y = 93
        let contact = WindowSample(), other = WindowSample(), probe = UIPanGestureRecognizer(target: nil, action: nil)
        contact.source = source; other.source = source
        let pan = UIPanGestureRecognizer(target: nil, action: nil), manager = NSObject(), input = ring.systemInput
        source.addGestureRecognizer(pan)
        defer { input.interrupt(); source.removeGestureRecognizer(pan); source.windowScene = nil }
        func setPoint(_ p: CGPoint) { contact.sample = source.convert(p, from: scene.screen.fixedCoordinateSpace) }
        func hit(_ p: CGPoint) -> Bool {
            setPoint(p); contact.samplePhase = .began
            return TPRuntimeWindowHost.observeRingGesture(0, recognizer: probe, touch: contact, participantActive: true, manager: manager)
        }
        @discardableResult func send(_ e: TPSystemRingInput.Event, _ state: UIGestureRecognizer.State) throws -> Bool {
            try input.receive(e, recognizer: pan, touch: contact, state: state, participantActive: true, manager: manager)
        }
        func start(_ point: CGPoint) throws {
            guard hit(point), !input.ownsSystemAction(pan, manager: manager),
                  try !input.receive(.admit, recognizer: pan, touch: other, state: .possible, participantActive: true, manager: manager),
                  try send(.admit, .possible), !input.ownsSystemAction(pan, manager: manager) else {
                throw RingOwnedChecks.Failure.assertion("Proposal changed manager, touch or operation")
            }
            try send(.down, .possible)
            guard input.ownsSystemAction(pan, manager: manager), !input.ownsSystemAction(pan, manager: other) else {
                throw RingOwnedChecks.Failure.assertion("Down lost its exact manager")
            }
        }
        func settle() async throws {
            try await Task.sleep(nanoseconds: 200_000_000)
            canvas.layoutIfNeeded(); carrier.layoutIfNeeded()
        }
        try await settle()
        guard let f = card.checkedProjection?.displayFrame, let root = card.view as? TPCardRootView,
              let region = root.hitRegion, region.window === carrier else {
            throw RingOwnedChecks.Failure.assertion("Missing card projection")
        }
        let home = CGPoint(x: f.midX, y: f.maxY + 10), side = CGPoint(x: f.minX + f.width * 0.21, y: f.minY - 10)
        guard !hit(CGPoint(x: f.midX, y: f.midY)), !hit(CGPoint(x: f.midX, y: 3)),
              card.panRegion(home, in: canvas) == TPGestureHome,
              card.panRegion(side, in: canvas) == TPGestureEdge else {
            throw RingOwnedChecks.Failure.assertion("Center or outside swallowed; wrong initial region")
        }
        contact.leaf = root
        guard !hit(home) else { throw RingOwnedChecks.Failure.assertion("Foreign foreground target stolen") }
        contact.leaf = nil
        try start(home)
        try send(.cancel, .cancelled)
        guard !card.isWindowMiniaturized, !input.ownsSystemAction(pan, manager: manager) else {
            throw RingOwnedChecks.Failure.assertion("Cancel retained its card")
        }
        // Two system recognizers admitted the same finger. Losing the first
        // before the first movement cannot discard the other one's real Down.
        let second = UIPanGestureRecognizer(target: nil, action: nil)
        source.addGestureRecognizer(second)
        func compete(_ alternateManager: AnyObject) throws {
            guard hit(side), try send(.admit, .possible),
                  try input.receive(.admit, recognizer: second, touch: contact, state: .possible,
                                    participantActive: true, manager: alternateManager) else {
                throw RingOwnedChecks.Failure.assertion("Cannot propose both recognizers")
            }
            try send(.down, .possible)
            try input.receive(.down, recognizer: second, touch: contact, state: .possible,
                              participantActive: true, manager: alternateManager)
            contact.samplePhase = .moved
            try send(.reset, .possible)
        }
        try compete(other)
        guard !input.ownsSystemAction(second, manager: other) else {
            throw RingOwnedChecks.Failure.assertion("Cancellation transferred to a foreign manager")
        }
        try compete(manager)
        guard !input.ownsSystemAction(pan, manager: manager), input.ownsSystemAction(second, manager: manager) else {
            throw RingOwnedChecks.Failure.assertion("Uncommitted pan lost its same-manager sibling")
        }
        setPoint(CGPoint(x: side.x+12,y: side.y+8))
        try input.receive(.move, recognizer: second, touch: contact, state: .began, participantActive: true, manager: manager)
        guard card.checkedPanPreview != nil else {
            throw RingOwnedChecks.Failure.assertion("First began movement did not preview")
        }
        contact.samplePhase = .cancelled
        try input.receive(.cancel, recognizer: second, touch: contact, state: .cancelled, participantActive: true, manager: manager)
        guard card.checkedPanPreview == nil, card.checkedProjection?.displayFrame == f,
              !input.ownsSystemAction(second, manager: manager) else {
            throw RingOwnedChecks.Failure.assertion("Cancelled contact committed")
        }
        source.removeGestureRecognizer(second)
        print("TWINPANE_A56_PAN_HANDOFF_PASS heldContact=true lostReset=true systemTouch=false")
        try await settle()
        try start(side)
        contact.samplePhase = .moved
        setPoint(CGPoint(x: side.x + 3, y: side.y + 1)); try send(.move, .began)
        setPoint(CGPoint(x: side.x + 8, y: side.y + 2)); try send(.move, .changed)
        setPoint(CGPoint(x: side.x + 25, y: side.y + 14)); try send(.move, .changed)
        contact.samplePhase = .ended
        try send(.up, .ended); try send(.reset, .possible)
        try await settle()
        guard let moved = card.checkedProjection?.displayFrame, moved != f, moved.size == f.size,
              !ring.presentation.isVisible else { throw RingOwnedChecks.Failure.assertion("No independent card movement") }
        let hold = CGPoint(x: moved.minX + moved.width * 0.21, y: moved.minY - 10)
        try start(hold)
        contact.samplePhase = .stationary
        try await Task.sleep(nanoseconds: 600_000_000)
        contact.samplePhase = .moved
        setPoint(CGPoint(x: hold.x, y: hold.y - 12)); try send(.move, .began)
        setPoint(CGPoint(x: hold.x, y: hold.y - 20)); try send(.move, .changed)
        setPoint(CGPoint(x: hold.x, y: hold.y - 36)); try send(.move, .changed)
        contact.samplePhase = .ended
        try send(.up, .ended); try send(.reset, .possible)
        try await settle()
        guard let scaled = card.checkedProjection?.displayFrame,
              scaled.width < moved.width, scaled.height < moved.height,
              abs(scaled.midX - moved.midX) < 0.01, abs(scaled.midY - moved.midY) < 0.01,
              !input.ownsSystemAction(pan, manager: manager) else {
            throw RingOwnedChecks.Failure.assertion("Held edge must resize around the existing center, then release")
        }
        print("TWINPANE_SYSTEM_EDGE_SCALE before=\(moved) after=\(scaled) realScene=false")
        let target = CGPoint(x: scaled.midX, y: scaled.maxY+10)
        try start(target)
        card.cancelCurrentGesture()
        contact.samplePhase = .ended; try send(.up, .failed)
        guard !card.isWindowMiniaturized else { throw RingOwnedChecks.Failure.assertion("Stale tap after epoch change") }
        try await settle()
        try start(target)
        contact.samplePhase = .ended; try send(.up, .failed); try send(.up, .failed)
        guard card.isWindowMiniaturized, !input.ownsSystemAction(pan, manager: manager),
              TPGestureContract.homePan(CGPoint(x: 0, y: -400)) == nil,
              TPGestureContract.homePan(CGPoint(x: 0, y: 400)) == nil,
              TPGestureContract.homePan(CGPoint(x: 802, y: 401)) == nil,
              TPGestureContract.homePan(CGPoint(x: 0, y: -401)) == .up,
              TPGestureContract.homePan(CGPoint(x: 0, y: 401)) == .down else {
            throw RingOwnedChecks.Failure.assertion("Tap, duplicate release or velocity gate")
        }
        try stack.removeCard(card)
        guard !hit(target) else { throw RingOwnedChecks.Failure.assertion("Retired card reclaimed point") }
        let quick = try TPCardViewController(checkingApplication: app, configuration: config, asIcon: false)
        try stack.addCard(quick)
        try await settle()
        let fast = QuickPan(target: nil, action: nil)
        source.addGestureRecognizer(fast)
        defer { source.removeGestureRecognizer(fast) }
        // Identical 27pt travel and -501pt/s release, with three different move histories.
        let starts: [UIGestureRecognizer.State?] = [nil, .changed, .began]
        for move in starts {
            guard hit(home), try input.receive(.admit, recognizer: fast, touch: contact, state: .possible,
                        participantActive: true, manager: manager) else {
                throw RingOwnedChecks.Failure.assertion("Missing quick home admission")
            }
            try input.receive(.down, recognizer: fast, touch: contact, state: .possible, participantActive: true, manager: manager)
            if let move {
                contact.samplePhase = .moved
                setPoint(CGPoint(x: home.x, y: home.y - 15))
                try input.receive(.move, recognizer: fast, touch: contact, state: move, participantActive: true, manager: manager)
            }
            contact.samplePhase = .ended
            setPoint(CGPoint(x: home.x, y: home.y - 27))
            try input.receive(.up, recognizer: fast, touch: contact, state: .ended, participantActive: true, manager: manager)
            try input.receive(.reset, recognizer: fast, touch: contact, state: .possible, participantActive: true, manager: manager)
            if move != .began {
                guard !quick.isRetired, !quick.isWindowMiniaturized, quick.parent === stack,
                      quick.checkedPanPreview == nil, !input.ownsSystemAction(fast, manager: manager) else {
                    throw RingOwnedChecks.Failure.assertion("Unbegun Home release took a card action")
                }
            }
        }
        guard quick.isRetired && quick.parent == nil else {
            throw RingOwnedChecks.Failure.assertion("Short upward release was treated as a tap")
        }
        print("TWINPANE_A57_HOME_PAN_PASS noMove=false changedOnly=false began=true systemTouch=false")
        print("TWINPANE_SYSTEM_CARD_ROUTE_PASS panFixture=true systemTouch=false realScene=false")
    }

    static func run(in carrier: UIWindow, canvas: TPWindowStackView,
                    edge: TPRingEdgeHandleView, settings: TPSettingsStore) throws {
        guard let root = edge.superview as? TPRuntimeRingRootView,
              let ring = root.next as? TPRuntimeRingController else {
            throw RingOwnedChecks.Failure.assertion("Missing exact edge owner")
        }
        let transform = carrier.transform, direction = ring.presentation.orientationRawValue
        let card = TPCardRootView(frame: canvas.bounds, acceptsInput: { true })
        let region = TPCardHitRegion.RegionView(frame: card.bounds)
        region.isUserInteractionEnabled = false; region.enabled = true
        card.addSubview(region); card.hitRegion = region; canvas.addSubview(card)
        defer {
            card.removeFromSuperview(); carrier.transform = transform
            ring.presentation.orientationRawValue = direction
            _ = canvas.synchronizeDisplayBasis?()
        }
        guard let scene = carrier.windowScene else {
            throw RingOwnedChecks.Failure.assertion("No carrier scene")
        }
        let foreign = UIWindow(windowScene: scene)
        foreign.frame = carrier.frame
        foreign.bounds.origin.y = 93
        let contact = WindowSample()
        contact.source = foreign
        let probe = UIPanGestureRecognizer(target: nil, action: nil)
        for d in [1, 3, 4] {
            ring.presentation.orientationRawValue = d
            for angle in [CGFloat.zero, CGFloat.pi] {
                carrier.transform = CGAffineTransform(rotationAngle: angle)
                guard canvas.synchronizeDisplayBasis?() == true,
                      let strip = edge.input.handleRects.first else {
                    throw RingOwnedChecks.Failure.assertion("Unsupported carrier fixture")
                }
                carrier.layoutIfNeeded()
                let start = CGPoint(x: strip.midX, y: strip.midY)
                // Unlike old upright-only overlap + card-free inversion tests,
                // this keeps a real card region overlapping the strip at pi.
                region.contentPath = Path(CGRect(x: start.x-16, y: start.y-16, width: 32, height: 32)).cgPath
                let local = edge.convert(start, from: canvas)
                let windowPoint = carrier.convert(start, from: canvas)
                guard TPRuntimeWindowHost.ownsEdgeHandles(edge, startingAt: local),
                      carrier.hitTest(windowPoint, with: nil) === edge else {
                    throw RingOwnedChecks.Failure.assertion("Overlapping card blocked strip d=\(d) angle=\(angle)")
                }
                let outside = d == 1 ? CGPoint(x: start.x, y: canvas.bounds.height * 0.22)
                                     : CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)
                for (physical, expected) in [(start, true), (outside, false)] {
                    contact.sample = foreign.convert(physical, from: scene.screen.fixedCoordinateSpace)
                    contact.requested = nil
                    let accepted = TPRuntimeWindowHost.observeRingGesture(0, recognizer: probe,
                        touch: contact, participantActive: true, manager: nil)
                    edge.input.interrupt()
                    guard contact.requested === foreign, accepted == expected else {
                        throw RingOwnedChecks.Failure.assertion("Foreign touch sampled in wrong basis")
                    }
                }
                settings.isModifyingRing = true
                let blocked = !edge.point(inside: local, with: nil)
                settings.isModifyingRing = false
                guard blocked else { throw RingOwnedChecks.Failure.assertion("Settings gate bypassed") }
            }
        }
    }
}
