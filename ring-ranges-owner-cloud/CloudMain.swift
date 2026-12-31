import UIKit
import SwiftUI
import Foundation
import Combine
import Darwin

@main
enum CloudMain {
    static func main() {
        NSLog("[TwinPaneCloud] startup=main")
        UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil,
                          NSStringFromClass(CloudTestDelegate.self))
    }
}

@MainActor
final class CloudTestDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    private var onMainThread: Bool { Thread.isMainThread }

    func application(_ application: UIApplication,
                     configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "TwinPaneCloud", sessionRole: session.role)
        configuration.delegateClass = CloudTestSceneDelegate.self
        return configuration
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        NSLog("[TwinPaneCloud] startup=didFinishLaunching")
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let trace = documents.appendingPathComponent("checks.stdout")
        guard freopen(trace.path, "w", stdout) != nil else {
            perror("CLOUD_TRACE_OPEN_FAILED")
            exit(2)
        }
        setbuf(stdout, nil)
        print("TWINPANE_PHASE launch")
        NSLog("[TwinPaneCloud] waiting for the test UIWindowScene")
        Task { @MainActor in
            var result: [String: Any]
            let code: Int32
            do {
                var waits = 0
                while self.window?.windowScene?.activationState != .foregroundActive && waits < 200 {
                    try await Task.sleep(nanoseconds: 50_000_000)
                    waits += 1
                }
                guard let window = self.window, let scene = window.windowScene,
                      scene.activationState == .foregroundActive else {
                    throw RingOwnedChecks.Failure.assertion("Missing active simulator UIWindowScene")
                }
                let keyboardLifecycleChecks = try TPKeyboardLifecycleChecks.run()
                let keyboardRouteChecks = try TPKeyboardLifecycleChecks.runRoute()
                print("TWINPANE_PHASE TPCardHandleUIKitChecks")
                let countTPCardHandleUIKitChecks = try await checkCardHandles(in: window)
                print("TWINPANE_TPCardHandleUIKitChecks_PASS count=\(countTPCardHandleUIKitChecks)")
                print("TWINPANE_PHASE active-scene-bootstrap")
                let mountedHandles = try await checkActiveSceneBootstrap(in: scene)
                print("TWINPANE_ACTIVE_SCENE_UIKIT_PASS actualHost=true actualRing=true privateDirectory=false")
                print("TWINPANE_PHASE state")
                let count = try RingOwnedChecks.run()
                print("TWINPANE_PHASE completion")
                let completionChecks = try await checkInitialCompletionRouting()
                print("TWINPANE_PHASE entry")
                let entryChecks = try await checkEntryOwnerControl(in: window)
                print("TWINPANE_PHASE motion")
                try renderMotionSamples()
                print("TWINPANE_PHASE hosted")
                try await checkHostedContent(in: window)
                print("TWINPANE_PHASE destination")
                try await checkOwnedDestination(in: window)
                print("TWINPANE_PHASE banner")
                try await checkLaunchBanner(in: window)
                print("TWINPANE_PHASE directory")
                try await renderDirectoryRows(in: window, folder: documents)
                print("TWINPANE_PHASE carriers")
                try await renderCarriers(in: window, folder: documents)
                print("TWINPANE_PHASE settings")
                try await renderCarrierSettings(in: window, folder: documents)
                let settingsVisualChecks = try await TPSettingsVisualChecks.run(in: window, folder: documents)
                print("TWINPANE_PHASE application-shortcuts")
                let shortcutChecks = try TPApplicationShortcutChecks.run()
                print("TWINPANE_PHASE edge-ranges")
                var edgeCount = 0
                try TPEdgeRangeChecks.run { passed, label in
                    guard passed else { throw RingOwnedChecks.Failure.assertion("edge: " + label) }
                    edgeCount += 1
                }
                print("TWINPANE_EDGE_RANGES_PASS count=\(edgeCount) systemTouch=false")
                print("TWINPANE_PHASE ring-shortcuts")
                try TPRingShortcutChecks.run()
                print("TWINPANE_PHASE card-gestures")
                let gestureCount = try TPCardGestureChecks.run()
                print("TWINPANE_CARD_GESTURES_PASS count=\(gestureCount) realScene=false")
                print("TWINPANE_PHASE TPGesturePortChecks")
                let countTPGesturePortChecks = try TPGesturePortChecks.run()
                print("TWINPANE_TPGesturePortChecks_PASS count=\(countTPGesturePortChecks)")
                print("TWINPANE_PHASE TPCardCornerChecks")
                let countTPCardCornerChecks = try TPCardCornerChecks.run(in: window)
                print("TWINPANE_TPCardCornerChecks_PASS count=\(countTPCardCornerChecks)")
                print("TWINPANE_PHASE TPMiniPortChecks")
                let countTPMiniPortChecks = try TPMiniPortChecks.run()
                print("TWINPANE_TPMiniPortChecks_PASS count=\(countTPMiniPortChecks)")
                print("TWINPANE_PHASE animation-lifecycle")
                let animationLifecycle = try await checkAnimationLifecycle(in: window)
                print("TWINPANE_ANIMATION_LIFECYCLE_PASS checks=8 realScene=false systemTouch=false physicalFrameRateValidated=false")
                result = ["status": "REAL_IOS_SIMULATOR_STATE_ASSERTIONS_PASS", "assertions": count,
                          "edgeRangeChecks": edgeCount, "cardGestureChecks": gestureCount,
                          "keyboardLifecycleChecks": keyboardLifecycleChecks,
                          "keyboardRouteChecks": keyboardRouteChecks,
                          "ringShortcutFixture": true,
                          "mountedHandles": mountedHandles,
                          "TPGesturePortChecks": countTPGesturePortChecks,
                          "TPCardHandleUIKitChecks": countTPCardHandleUIKitChecks,
                          "TPCardCornerChecks": countTPCardCornerChecks,
                          "TPMiniPortChecks": countTPMiniPortChecks,
                          "animationLifecycle": animationLifecycle,
                          "mainThread": self.onMainThread, "simulator": true,
                          "initialCompletionChecks": completionChecks,
                          "entryOwnerChecks": entryChecks,
                          "activeSceneBootstrapUIKitCheck": true,
                          "applicationShortcutChecks": shortcutChecks,
                          "settingsOpenCloseReopenUIKitCheck": true,
                          "settingsVisualChecks": settingsVisualChecks,
                          "systemVersion": UIDevice.current.systemVersion,
                          "bundleID": Bundle.main.bundleIdentifier!]
                code = 0
            } catch {
                result = ["status": "REAL_IOS_SIMULATOR_STATE_ASSERTIONS_FAILED",
                          "error": String(reflecting: error), "mainThread": self.onMainThread]
                code = 1
            }
            guard fflush(stdout) == 0 else {
                perror("CLOUD_TRACE_FLUSH_FAILED")
                exit(2)
            }
            do {
                let output = try String(contentsOf: trace, encoding: .utf8)
                result["checksOutput"] = output
                let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
                try data.write(to: documents.appendingPathComponent("cloud-result.json"), options: .atomic)
                exit(code)
            } catch {
                print("CLOUD_RESULT_WRITE_FAILED \(String(reflecting: error))")
                fflush(stdout)
                exit(2)
            }
        }
        return true
    }
}

@MainActor
final class CloudTestSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        self.window = window
        window.makeKeyAndVisible()
        (UIApplication.shared.delegate as? CloudTestDelegate)?.window = window
    }
}

// Binder, Ring, store and settings containment below are production code.
// The two-app directory is a named local fixture: no private catalog or launch.
@MainActor
private func checkActiveSceneBootstrap(in scene: UIWindowScene) async throws -> [String] {
    guard TPActiveSceneReconcileForSimulator(scene),
          let store = try TPRuntimeWindowHost.mountedRingSettings() else {
        throw RingOwnedChecks.Failure.assertion("Active Scene did not create the production Ring/store")
    }
    let owner = try TPRuntimeWindowHost.currentOwner()
    let firstID = "fixture.shortcut.notes", secondID = "fixture.shortcut.calendar"
    var orientations: [String: Int] = [:]
    let applications = try TPRuntimeSettingsEntry.settingsApplications([
        ["bundleIdentifier": firstID, "displayName": "Fixture Notes", "isSystem": false,
         "launchOrientation": 1, "image": UIImage(systemName: "note.text")!],
        ["bundleIdentifier": secondID, "displayName": "Fixture Calendar", "isSystem": true,
         "launchOrientation": 3, "image": UIImage(systemName: "calendar")!]
    ], launchOrientations: &orientations)
    try store.refreshRuntimeApplications(applications)
    try store.apply(.setApplicationShortcut(bundleID: secondID, enabled: true))
    try store.apply(.setApplicationShortcut(bundleID: firstID, enabled: true))
    guard store.snapshot.headerApplicationIDs == [secondID, firstID] else {
        throw RingOwnedChecks.Failure.assertion("Production Store did not populate header shortcuts")
    }
    let windows = scene.windows.filter { $0.rootViewController is TPWindowStackController }
    guard windows.count == 1, let window = windows.first, !window.isHidden,
          window.windowScene === scene,
          let stack = window.rootViewController as? TPWindowStackController else {
        throw RingOwnedChecks.Failure.assertion("Production host window is not attached to its exact Scene")
    }
    guard TPActiveSceneReconcileForSimulator(scene),
          try TPRuntimeWindowHost.currentOwner() === owner,
          try TPRuntimeWindowHost.mountedRingSettings() === store else {
        throw RingOwnedChecks.Failure.assertion("Repeated reconciliation replaced the exact owner/store")
    }
    var mounted = [String]()
    func checkHandles(_ state: String, editing: Bool) throws {
        print("TWINPANE_PHASE handles-\(state)")
        window.layoutIfNeeded()
        try TPGesturePortChecks.checkMounted(in: window, editing: editing)
        mounted.append(state)
    }
    try checkHandles("active", editing: false)
    let center = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
    let oldButton = stack.view.convert(CGPoint(x: max(8, window.bounds.width - 64) + 24,
        y: max(64, window.bounds.midY - 24) + 24), to: window)
    guard !stack.view.subviews.contains(where: { $0 is TPRuntimeEntryHandle }),
          window.hitTest(center, with: nil) == nil, window.hitTest(oldButton, with: nil) == nil,
          let ring = stack.children.compactMap({ $0 as? TPRuntimeRingController }).first,
          let handles = (ring.view as? TPRuntimeRingRootView)?.edgeHandles,
          let strip = handles.input.handleRects.first else {
        throw RingOwnedChecks.Failure.assertion("Idle hit leaked, or the invisible strip was not mounted")
    }
    let stripPoint = handles.convert(CGPoint(x: strip.midX, y: strip.midY), to: window)
    guard window.hitTest(stripPoint, with: nil) === handles else {
        throw RingOwnedChecks.Failure.assertion("Uncovered strip is no longer reachable")
    }
    try await checkLaunchRecovery(window, store, handles, stripPoint)
    func hitsEditor(_ editor: TPRuntimeSettingsPresentationController) -> Bool {
        guard let target = window.hitTest(center, with: nil) else { return false }
        return target === editor.view || target.isDescendant(of: editor.view)
    }
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        TPRuntimeWindowHost.presentSettings(settings: store, launchOrientations: orientations) { error in
            if let error { continuation.resume(throwing: error) }
            else { continuation.resume(returning: ()) }
        }
    }
    guard store.isModifyingRing,
          let presenter = stack.children.compactMap({ $0 as? TPRuntimeSettingsPresentationController }).first,
          presenter.parent === stack else {
        throw RingOwnedChecks.Failure.assertion("Settings did not join the production host hierarchy")
    }
    try await Task.sleep(nanoseconds: 150_000_000)
    try checkHandles("editing", editing: true)
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    var rendered = false
    let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
    let openedImage = renderer.image { _ in
        rendered = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    guard rendered, let openedPNG = openedImage.pngData() else {
        throw RingOwnedChecks.Failure.assertion("Settings rendered no UIKit image")
    }
    try openedPNG.write(to: documents.appendingPathComponent("owned-settings-shortcuts.png"))
    guard store.snapshot.page == .gestures else {
        throw RingOwnedChecks.Failure.assertion("Expected initial gestures page before directory update")
    }
    let previousRevision = store.snapshot.revision
    let directorySnapshot = try store.apply(.selectPage(.system))
    guard directorySnapshot.page == .system, store.snapshot.page == .system,
          directorySnapshot.revision == previousRevision + 1,
          store.snapshot.revision == directorySnapshot.revision else {
        throw RingOwnedChecks.Failure.assertion("External directory action did not synchronously commit exact page/revision")
    }
    try await checkAndCaptureRenderedSystemDirectory(window: window, store: store,
        expectedRevision: directorySnapshot.revision, folder: documents)
    guard let close = presenter.view.subviews.compactMap({ $0 as? UIButton }).first(where: {
        $0.accessibilityLabel == "关闭 TwinPane 设置"
    }) else {
        throw RingOwnedChecks.Failure.assertion("Production settings close control missing")
    }
    // Probe the real host window, not only the edge recognizer. Leave the full-screen
    // view attached and interactive while its editor is inactive (stale-view case).
    let closePoint = close.convert(CGPoint(x: close.bounds.midX, y: close.bounds.midY), to: window)
    guard hitsEditor(presenter), window.hitTest(closePoint, with: nil) === close else {
        throw RingOwnedChecks.Failure.assertion("Active editor or its close button was blocked")
    }
    store.isModifyingRing = false
    guard presenter.view.window === window, presenter.view.isUserInteractionEnabled,
          stack.view.hitTest(window.convert(center, to: stack.view), with: nil) != nil,
          window.hitTest(center, with: nil) == nil else {
        throw RingOwnedChecks.Failure.assertion("Inactive attached editor did not pass through the window")
    }
    store.isModifyingRing = true
    guard hitsEditor(presenter) else { throw RingOwnedChecks.Failure.assertion("Restored editor is unreachable") }
    // A small synthetic content region on a production card root, below settings.
    let card = TPCardRootView(frame: stack.view.bounds, acceptsInput: { true })
    let point = card.convert(stripPoint, from: window)
    let interiorPoint = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
    let interior = card.convert(interiorPoint, from: window)
    let emptyPoint = CGPoint(x: window.bounds.midX, y: 18)
    var fixturePath = Path(CGRect(x: point.x - 16, y: point.y - 16, width: 32, height: 32))
    fixturePath.addPath(Path(CGRect(x: interior.x - 16, y: interior.y - 16, width: 32, height: 32)))
    let region = TPCardHitRegion.RegionView(frame: card.bounds)
    region.isUserInteractionEnabled = false
    region.enabled = true
    region.contentPath = fixturePath.cgPath
    card.addSubview(region)
    card.hitRegion = region
    stack.view.addSubview(card)
    func transparentAndCardHits() -> Bool {
        window.hitTest(emptyPoint, with: nil) == nil && window.hitTest(interiorPoint, with: nil) === card &&
            window.hitTest(oldButton, with: nil) == nil
    }
    func launcherBeatsOverlappingCard() -> Bool {
        !store.isModifyingRing && transparentAndCardHits() && window.hitTest(stripPoint, with: nil) === handles
    }
    var closeReads = [Bool]()
    let observation = store.$isModifyingRing.dropFirst().sink { editing in
        guard !editing else { return }
        closeReads.append(presenter.view.window === window && !presenter.view.isUserInteractionEnabled && transparentAndCardHits())
    }
    close.sendActions(for: .touchUpInside)
    observation.cancel()
    guard closeReads == [true], launcherBeatsOverlappingCard() else {
        throw RingOwnedChecks.Failure.assertion("Editor hid the overlapping card or claimed the background during synchronous close: \(closeReads)")
    }
    card.removeFromSuperview()
    guard !store.isModifyingRing, presenter.parent == nil,
          try TPRuntimeWindowHost.currentOwner() === owner,
          !stack.children.contains(where: { $0 is TPRuntimeSettingsPresentationController }) else {
        throw RingOwnedChecks.Failure.assertion("Actual close control did not detach only its own session")
    }
    try checkHandles("restored", editing: false)
    // User case: both shortcuts already selected, real editor just closed.
    // Only the gesture samples are fixtures, never attempt a launch here.
    guard ring.parent === stack, let rect = ring.systemInput.handleRects.first else {
        throw RingOwnedChecks.Failure.assertion("No mounted edge after closing settings")
    }
    let pan = A31CanvasPan(target: nil, action: nil)
    let grabber = UIPanGestureRecognizer(target: nil, action: nil)
    let partial = UIView(frame: CGRect(x: 12, y: 10, width: 34, height: 65))
    partial.isUserInteractionEnabled = false
    stack.view.addSubview(partial)
    partial.addGestureRecognizer(pan)
    partial.addGestureRecognizer(grabber)
    let contact = NSObject()
    let input = ring.systemInput
    pan.sample = CGPoint(x: rect.midX, y: rect.midY)
    guard try input.receive(.hit, recognizer: pan, touch: contact, state: .possible,
                            participantActive: true, hitPoint: pan.sample),
          try input.receive(.grabber, recognizer: grabber, touch: contact, state: .possible,
                            participantActive: true),
          try input.receive(.admit, recognizer: pan, touch: contact, state: .possible,
                            participantActive: true) else {
        throw RingOwnedChecks.Failure.assertion("No Fluid admission after a Grabber-first query")
    }
    print("TWINPANE_CLOSED_EDITOR_RING_BEFORE_DOWN " +
          "revision=\(store.snapshot.revision) " +
          "headerIDs=\(store.snapshot.headerApplicationIDs) " +
          "editing=\(store.isModifyingRing)")
    try input.receive(.down, recognizer: pan, touch: contact, state: .possible, participantActive: true)
    try input.receive(.move, recognizer: pan, touch: contact, state: .began, participantActive: true)
    for dx in [12, 110] {
        pan.travel.x = CGFloat(dx) * (rect.midX < window.bounds.midX ? 1 : -1)
        pan.sample.x = rect.midX + pan.travel.x
        try input.receive(.move, recognizer: pan, touch: contact, state: .changed, participantActive: true)
    }
    let observedVisible = ring.presentation.isVisible
    let observedCanvas = pan.measuredIn === stack.view
    let observedHeaderIDs = store.snapshot.headerApplicationIDs
    let observedHeaderMatch = observedHeaderIDs == [secondID, firstID]
    print("TWINPANE_CLOSED_EDITOR_RING_CONDITIONS " +
          "visible=\(observedVisible) " +
          "scale=\(ring.presentation.scale) " +
          "measuredCanvas=\(observedCanvas) " +
          "measuredPartial=\(pan.measuredIn === partial) " +
          "measuredNil=\(pan.measuredIn == nil) " +
          "headerMatch=\(observedHeaderMatch) " +
          "headerIDs=\(observedHeaderIDs) " +
          "revision=\(store.snapshot.revision) " +
          "editing=\(store.isModifyingRing) " +
          "ringExactWindow=\(ring.viewIfLoaded?.window === window) " +
          "canvasExactWindow=\(stack.viewIfLoaded?.window === window) " +
          "windowHidden=\(window.isHidden)")
    guard ring.presentation.isVisible, pan.measuredIn === stack.view, store.snapshot.headerApplicationIDs == [secondID, firstID] else {
        throw RingOwnedChecks.Failure.assertion("Mounted ring stayed hidden before release or used the partial input view")
    }
    try input.receive(.cancel, recognizer: pan, touch: contact, state: .cancelled, participantActive: true)
    partial.removeFromSuperview()
    guard !ring.presentation.isVisible else { throw RingOwnedChecks.Failure.assertion("Cancel retained ring") }
    print("TWINPANE_CLOSED_EDITOR_RING_PASS visibleBeforeUp=true partialSource=true shortcuts=2 systemTouch=false")
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        TPRuntimeWindowHost.presentSettings(settings: store, launchOrientations: orientations) { error in
            if let error { continuation.resume(throwing: error) }
            else { continuation.resume(returning: ()) }
        }
    }
    guard store.isModifyingRing, store.snapshot.headerApplicationIDs == [secondID, firstID],
          let reopened = stack.children.compactMap({ $0 as? TPRuntimeSettingsPresentationController }).first,
          reopened !== presenter, try TPRuntimeWindowHost.currentOwner() === owner else {
        throw RingOwnedChecks.Failure.assertion("Settings reopen lost shortcuts or replaced the exact owner")
    }
    window.layoutIfNeeded()
    guard hitsEditor(reopened) else { throw RingOwnedChecks.Failure.assertion("New editor did not own center") }
    print("TWINPANE_SETTINGS_HIT_PASS idle=true editing=true inactiveAttached=true reentrant=true cardFixture=true launcherBeatsCard=true oldButtonPasses=true reopened=true systemTouch=false")
    print("TWINPANE_SETTINGS_CYCLE_PASS actualControl=true shortcuts=2 reopen=true privateDirectory=false privateLaunch=false")
    guard TPActiveSceneRetireForSimulator(scene), window.isHidden, window.windowScene == nil,
          !store.isModifyingRing else {
        throw RingOwnedChecks.Failure.assertion("Exact Scene retirement left a visible host or settings session")
    }
    try TPRuntimeWindowHost.retireActiveScene(scene)
    let borrowed = A31CarrierFixture(windowScene: scene)
    let original = UIViewController()
    // An App-like full-screen interactive carrier root must not swallow the
    // canvas strips. Keep the original root/control and verify empty pass-through.
    original.view.isUserInteractionEnabled = true
    borrowed.rootViewController = original
    borrowed.frame = scene.screen.bounds
    borrowed.isHidden = false
    let indicator = UIButton(frame: CGRect(x: 14, y: 12, width: 40, height: 30))
    borrowed.addSubview(indicator)
    borrowed.layoutIfNeeded()
    let originalCenter = borrowed.hitTest(center, with: nil)
    try TPRuntimeWindowHost.bindActiveScene(scene, statusBarClass: A31CarrierFixture.self)
    borrowed.layoutIfNeeded()
    guard borrowed.rootViewController === original, borrowed.windowScene === scene, !borrowed.isHidden,
          let canvas = borrowed.subviews.first(where: { $0 is TPWindowStackView }) as? TPWindowStackView,
          canvas.hitTest(center, with: nil) == nil, borrowed.hitTest(center, with: nil) === originalCenter,
          borrowed.hitTest(CGPoint(x: 34, y: 27), with: nil) === indicator,
          let edge = borrowed.hitTest(stripPoint, with: nil) as? TPRingEdgeHandleView,
          edge.isDescendant(of: canvas), edge.input !== input,
          let restored = try TPRuntimeWindowHost.mountedRingSettings(), restored !== store,
          restored.preferences.shortcutApplicationIDs == [secondID, firstID] else {
        throw RingOwnedChecks.Failure.assertion("Borrowed canvas mutated the carrier, blocked blank space or lost order")
    }
    try restored.refreshRuntimeApplications(applications)
    edge.input.acceptLaunchOrientations(orientations)
    let local = A31CanvasPan(target: nil, action: nil)
    edge.addGestureRecognizer(local)
    let start = edge.convert(stripPoint, from: borrowed)
    let localTouch = NSObject()
    local.sample = start
    try edge.input.receiveHandle(.down, recognizer: local, touch: localTouch, state: .possible, start: start)
    try edge.input.receiveHandle(.move, recognizer: local, touch: localTouch, state: .began)
    for step in [12, 110] {
        local.travel.x = CGFloat(step) * (start.x < center.x ? 1 : -1)
        local.sample.x = start.x + local.travel.x
        try edge.input.receiveHandle(.move, recognizer: local, touch: localTouch, state: .changed)
    }
    guard let root = edge.superview as? TPRuntimeRingRootView,
          let mountedController = root.next as? TPRuntimeRingController,
          mountedController.presentation.isVisible, local.measuredIn === canvas else {
        throw RingOwnedChecks.Failure.assertion("Borrowed-window handle did not expand on the mounted canvas")
    }
    try edge.input.receiveHandle(.cancel, recognizer: local, touch: localTouch, state: .cancelled)
    guard !mountedController.presentation.isVisible, !edge.input.trackingHandle else {
        throw RingOwnedChecks.Failure.assertion("Borrowed-window cancellation retained the live sequence")
    }
    try TPTriggerBasisUIKitChecks.run(in: borrowed, canvas: canvas, edge: edge, settings: restored)
    print("TWINPANE_TRIGGER_BASIS_OVERLAP_PASS directions=3 transforms=2 cardOverlap=true settingsBlocked=true systemTouch=false")
    // Exercise the real host/window/hit-test code, but not physical UITouch or
    // SpringBoard. The same portrait bottom point must survive carrier inversion.
    let fixed = scene.screen.fixedCoordinateSpace
    let physicalBottom = CGPoint(x: stripPoint.x, y: stripPoint.y)
    let physicalTop = CGPoint(x: stripPoint.x, y: 24)
    for angle in [CGFloat.zero, CGFloat.pi, CGFloat.zero] {
        borrowed.transform = CGAffineTransform(rotationAngle: angle)
        guard canvas.synchronizeDisplayBasis?() == true else {
            throw RingOwnedChecks.Failure.assertion("Rigid carrier inversion was rejected")
        }
        borrowed.layoutIfNeeded()
        let bottom = borrowed.convert(physicalBottom, from: fixed)
        let top = borrowed.convert(physicalTop, from: fixed)
        let physicalStart = canvas.convert(CGPoint(x: start.x, y: start.y), to: fixed)
        guard abs(physicalStart.x - physicalBottom.x) < 0.001,
              abs(physicalStart.y - physicalBottom.y) < 0.001,
              borrowed.hitTest(bottom, with: nil) === edge,
              borrowed.hitTest(top, with: nil) !== edge,
              borrowed.rootViewController === original else {
            throw RingOwnedChecks.Failure.assertion("Carrier inversion moved the portrait bottom strip")
        }
        restored.isModifyingRing = true
        guard borrowed.hitTest(bottom, with: nil) !== edge else {
            throw RingOwnedChecks.Failure.assertion("Editor admitted a normalized edge")
        }
        restored.isModifyingRing = false
    }
    borrowed.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
    guard canvas.synchronizeDisplayBasis?() == false else {
        throw RingOwnedChecks.Failure.assertion("Partial/scaled carrier was accepted")
    }
    borrowed.transform = .identity
    guard canvas.synchronizeDisplayBasis?() == true else {
        throw RingOwnedChecks.Failure.assertion("Restored carrier stayed disabled")
    }
    print("TWINPANE_CANVAS_BASIS_PASS upright=true inverted=true editorBlocked=true scaledRejected=true opaqueRoot=true systemTouch=false")
    try await checkLaunchRecovery(borrowed, restored, edge, stripPoint)
    try TPRuntimeWindowHost.retireActiveScene(scene)
    guard !borrowed.subviews.contains(where: { $0.accessibilityIdentifier == "TwinPane.launchError" || $0.accessibilityIdentifier == "TwinPane.cancelWait" || $0.accessibilityIdentifier == "TwinPane.launchLayers" }),
          TPRuntimeFirstLaunch.waitingLaunch(for: "fixture.twinpane.recovery", settings: restored) == nil,
          canvas.superview == nil, !borrowed.isHidden, borrowed.windowScene === scene,
          borrowed.hitTest(stripPoint, with: nil) !== edge,
          borrowed.rootViewController === original else {
        throw RingOwnedChecks.Failure.assertion("Borrowed carrier was torn down with its content")
    }
    print("TWINPANE_LAYERS_FIRST_PASS passive=true delayedCancel=true noModal=true fixtureLayers=true realScene=false")
    print("TWINPANE_OPEN_RECOVERY_PASS independent=true borrowed=true noTapTimeout=true realScene=false systemTouch=false")
    borrowed.isHidden = true
    borrowed.windowScene = nil
    print("TWINPANE_BORROWED_WINDOW_PASS rootPreserved=true restoredApps=2 transparentCenter=true localVisibleBeforeUp=true privateWindow=false")
    return mounted
}

// Only the first-open request and arriving object are fixtures. Reuse the mounted
// host, its real input gate, UIWindow, UIButton, callbacks and main-queue deadlines.
@MainActor
private func checkLaunchRecovery(_ window: UIWindow, _ settings: TPSettingsStore,
                                 _ handle: TPRingEdgeHandleView, _ point: CGPoint) async throws {
    let carrier = window as? A31CarrierFixture
    guard let ringRoot = handle.superview as? TPRuntimeRingRootView,
          ringRoot.edgeHandles === handle,
          let canvas = ringRoot.superview as? TPWindowStackView,
          canvas.window === window, handle.window === window else {
        throw RingOwnedChecks.Failure.assertion("Recovery fixture lost its exact mounted canvas")
    }
    let id = "fixture.twinpane.recovery"
    let outside = CGPoint(x: 34, y: 27)
    let middle = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
    let previous = window.hitTest(outside, with: nil)
    let center = window.hitTest(middle, with: nil)
    let initial = window.subviews
    func notice() -> UILabel? {
        window.subviews.first(where: { $0.accessibilityIdentifier == "TwinPane.launchError" }) as? UILabel
    }
    func button() -> UIButton? {
        canvas.subviews.first(where: {
            $0.accessibilityIdentifier == "TwinPane.cancelWait"
        }) as? UIButton
    }
    func layers() -> UIView? {
        canvas.subviews.first(where: {
            $0.accessibilityIdentifier == "TwinPane.launchLayers"
        })
    }
    func waiting() -> TPRuntimeFirstLaunch? {
        TPRuntimeFirstLaunch.waitingLaunch(for: id, settings: settings)
    }
    var failedRelease = "none"
    // Keep the same short circuit; hitTest synchronizes the canvas, so never replay it for tracing.
    func clause(_ ok: Bool, _ key: String) -> Bool {
        if !ok { failedRelease = key }
        return ok
    }
    func released() -> Bool {
        clause(canvas.window === window, "canvasWindow") && clause(ringRoot.superview === canvas, "ringParent") &&
            clause(handle.superview === ringRoot, "handleParent") && clause(ringRoot.edgeHandles === handle, "handleIdentity") &&
            clause(canvas.subviews.allSatisfy({ $0.accessibilityIdentifier != "TwinPane.cancelWait" &&
                $0.accessibilityIdentifier != "TwinPane.launchLayers" && $0.accessibilityIdentifier != "TwinPane.entry" }), "feedbackResidue") &&
            clause(waiting() == nil, "pending") && clause(window.hitTest(point, with: nil) === handle, "edgeHit") &&
            clause(window.hitTest(outside, with: nil) === previous, "outsideHit") &&
            clause(window.hitTest(middle, with: nil) === center, "centerHit") &&
            clause(window.rootViewController?.presentedViewController == nil, "modal")
    }
    let cancelPoint = CGPoint(x: window.bounds.midX, y: window.safeAreaInsets.top + 36)
    let underCancel = window.hitTest(cancelPoint, with: nil)
    func reserve() throws -> TPRuntimeFirstLaunch {
        let ticket = try TPRuntimeFirstLaunch.beginFeedbackFixture(id, settings: settings)
        guard waiting() === ticket, ticket.waitingCompletion != nil, button() == nil, layers() == nil,
              window.hitTest(cancelPoint, with: nil) === underCancel, window.hitTest(point, with: nil) !== handle,
              window.hitTest(outside, with: nil) === previous, window.hitTest(middle, with: nil) === center,
              window.rootViewController?.presentedViewController == nil else {
            throw RingOwnedChecks.Failure.assertion("The immediate gate must not add a hit surface")
        }
        return ticket
    }
    func revealed(_ ticket: TPRuntimeFirstLaunch) async throws -> UIButton {
        let entered = DispatchTime.now().uptimeNanoseconds
        failedRelease = "button"
        await afterMain(0.60)
        let wake = DispatchTime.now().uptimeNanoseconds
        guard let current = button(),
              clause(current.frame.height >= 44, "height"),
              clause(waiting() === ticket, "waiting"),
              clause(current.frame.height == current.frame.width, "square"),
              clause(current.frame.width <= 52, "width"),
              clause(current.currentTitle == "取消", "title"),
              clause(current.currentImage == nil, "noCrossImage"),
              clause(current.accessibilityLabel == "取消打开浮窗", "label"),
              clause(current.layer.cornerRadius == current.frame.width / 2, "radius"),
              clause(current.isEnabled, "enabled"),
              clause(!current.isHidden, "visible"),
              clause(current.superview === canvas, "parent"),
              clause(current.window === window, "window"),
              clause(canvas.subviews.filter({ $0.accessibilityIdentifier == "TwinPane.cancelWait" }).count == 1, "unique"),
              clause(window.hitTest(current.convert(CGPoint(x: current.bounds.midX, y: current.bounds.midY), to: window), with: nil) === current, "centerHit"),
              clause(window.hitTest(point, with: nil) !== handle, "edgeHit"),
              clause(window.hitTest(outside, with: nil) === previous, "outsideHit"),
              clause(window.hitTest(middle, with: nil) === center, "middleHit"),
              clause(window.rootViewController?.presentedViewController == nil, "noModal") else {
            print("TWINPANE_REVEAL_FAILURE first=\(failedRelease) ticket=\(ObjectIdentifier(ticket)) borrowed=\(carrier != nil) enteredNS=\(entered) wakeNS=\(wake) endNS=\(DispatchTime.now().uptimeNanoseconds) completion=\(ticket.waitingCompletion != nil)")
            throw RingOwnedChecks.Failure.assertion("Missing exact cancel action, lost background hit or modal wait")
        }
        return current
    }
    func afterMain(_ seconds: Double = 0) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { done.resume() }
        }
    }
    guard released() else { throw RingOwnedChecks.Failure.assertion("Missing idle input before launch") }
    let quick = try reserve()
    do {
        _ = try TPRuntimeFirstLaunch.beginFeedbackFixture(id + ".other", settings: settings)
        throw RingOwnedChecks.Failure.assertion("Second wait admitted before reveal")
    } catch TPConfigurationError.invalid(let reason) {
        guard reason.contains("取消本次打开"), waiting() === quick,
              TPRuntimeFirstLaunch.waitingLaunch(for: id + ".other", settings: settings) == nil else {
            throw RingOwnedChecks.Failure.assertion("Collision stole the original reservation")
        }
    }
    await afterMain(0.18)
    guard button() == nil, waiting() === quick, window.hitTest(cancelPoint, with: nil) === underCancel else {
        throw RingOwnedChecks.Failure.assertion("Early cancel control became visible or took a hit")
    }
    quick.cancelIfStillWaiting()
    await afterMain(0.60)
    guard released(), quick.waitingCompletion == nil, notice() == nil else {
        throw RingOwnedChecks.Failure.assertion("Finished request resurrected delayed feedback")
    }

    // Drive the production observer, registration race, mounting and hand-off guards.
    // Only the raw Scene and returned layer UIViews are test doubles.
    let input = try TPRuntimeLaunchConfiguration.make(preferences: settings.preferences.forLaunch(of: id),
        orientation: 1, screenBounds: window.screen.bounds, canvasBounds: window.bounds)
    let layout = try TPWindowConfiguration(input)
    let scene = TPWaitingSceneFixture()
    let foreign = TPWaitingSceneFixture()
    var currentConfiguration = true
    var updates = 0
    var candidates = [UIView]()
    let preview = try TPRuntimeFirstLaunch.beginFeedbackFixture(id, settings: settings, layout: layout,
        origin: CGPoint(x: 0.2, y: 0.75), current: { currentConfiguration }, layers: { target in
            guard target === scene else { throw RingOwnedChecks.Failure.assertion("Foreign Scene sampled") }
            updates += 1
            return candidates
        })
    guard let entrance = canvas.subviews.first(where: { $0.accessibilityIdentifier == "TwinPane.entry" }),
          !entrance.isHidden, !entrance.isUserInteractionEnabled, entrance.accessibilityElementsHidden,
          entrance.bounds.size == layout.initialFrame.size, waiting() === preview,
          preview.card == nil, layers() == nil, window.hitTest(middle, with: nil) === center else {
        throw RingOwnedChecks.Failure.assertion("First release has no passive entry or stole center")
    }
    try preview.observeReturnedScene(foreign, bundleIdentifier: id + ".wrong")
    try preview.observeReturnedScene(scene, bundleIdentifier: id)
    preview.fixtureLayerUpdate(foreign)
    await afterMain()
    guard waiting() === preview, scene.observer === preview, updates == 1, layers() == nil else {
        throw RingOwnedChecks.Failure.assertion("Empty or foreign layers created a card")
    }
    let back = UIView(), front = UIView()
    candidates = [back, front]
    preview.fixtureLayerUpdate(scene)
    await afterMain()
    let previewPanel = layers()
    func viewID(_ view: UIView?) -> String {
        guard let view else { return "nil" }
        return "\(String(reflecting: type(of: view))) \(ObjectIdentifier(view))"
    }
    let mountEvidence: [String: Any] = [
        "borrowed": carrier != nil, "window": viewID(window), "canvas": viewID(canvas),
        "rootController": window.rootViewController.map { String(reflecting: type(of: $0)) } ?? "nil",
        "windowChildren": window.subviews.map { viewID($0) },
        "canvasAncestors": Array(sequence(first: canvas as UIView, next: { $0.superview })).map { viewID($0) },
        "handle": viewID(handle), "panel": viewID(previewPanel),
        "panelCount": canvas.subviews.filter { $0.accessibilityIdentifier == "TwinPane.launchLayers" }.count,
        "buttonCount": canvas.subviews.filter { $0.accessibilityIdentifier == "TwinPane.cancelWait" }.count,
        "backParent": viewID(back.superview), "frontParent": viewID(front.superview),
        "backWindow": viewID(back.window), "frontWindow": viewID(front.window),
        "centerHit": viewID(window.hitTest(middle, with: nil)), "expectedCenterHit": viewID(center),
        "outsideHit": viewID(window.hitTest(outside, with: nil)), "expectedOutsideHit": viewID(previous),
        "waiting": waiting() === preview, "observer": scene.observer === preview,
        "currentConfiguration": currentConfiguration, "inactive": !scene.isActive,
        "noCard": preview.card == nil, "updates": updates
    ]
    let mountJSON = try JSONSerialization.data(withJSONObject: mountEvidence, options: [.sortedKeys])
    print("TWINPANE_PREVIEW_MOUNT " + String(decoding: mountJSON, as: UTF8.self))
    guard let panel = previewPanel, entrance.isHidden else {
        throw RingOwnedChecks.Failure.assertion("Inactive ordered preview absent; see TWINPANE_PREVIEW_MOUNT")
    }
    let previewChecks: [String: Bool] = [
        "exactCanvas": panel.superview === canvas,
        "panelWindow": panel.window === window,
        "uniquePanel": canvas.subviews.filter { $0.accessibilityIdentifier == "TwinPane.launchLayers" }.count == 1,
        "passive": !panel.isUserInteractionEnabled,
        "midX": abs(panel.frame.midX - layout.initialFrame.midX) < 0.01,
        "midY": abs(panel.frame.midY - layout.initialFrame.midY) < 0.01,
        "width": abs(panel.frame.width - layout.initialFrame.width) < 0.01,
        "height": abs(panel.frame.height - layout.initialFrame.height) < 0.01,
        "referenceBounds": back.bounds.size == layout.referenceSize,
        "scaledWidth": abs(back.frame.width - panel.bounds.width) < 0.01,
        "accessibilityHidden": panel.accessibilityElementsHidden,
        "clipped": panel.clipsToBounds,
        "layerCount": panel.subviews.count == 2,
        "firstLayer": panel.subviews.first === back,
        "lastLayer": panel.subviews.last === front,
        "window": back.window === window,
        "centerHit": window.hitTest(middle, with: nil) === center,
        "outsideHit": window.hitTest(outside, with: nil) === previous,
        "noCard": preview.card == nil,
        "inactive": !scene.isActive,
        "sampleCount": updates == 2
    ]
    let failedPreviewChecks = previewChecks.keys.sorted().filter { previewChecks[$0] == false }
    let previewEvidence: [String: Any] = [
        "borrowed": carrier != nil, "checks": previewChecks, "failed": failedPreviewChecks,
        "panelFrame": [panel.frame.minX, panel.frame.minY, panel.frame.width, panel.frame.height],
        "expectedFrame": [layout.initialFrame.minX, layout.initialFrame.minY,
                          layout.initialFrame.width, layout.initialFrame.height],
        "backBounds": [back.bounds.width, back.bounds.height],
        "expectedReference": [layout.referenceSize.width, layout.referenceSize.height],
        "backFrame": [back.frame.minX, back.frame.minY, back.frame.width, back.frame.height],
        "windowBounds": [window.bounds.width, window.bounds.height],
        "canvasBounds": [canvas.bounds.width, canvas.bounds.height],
        "updates": updates
    ]
    let previewJSON = try JSONSerialization.data(withJSONObject: previewEvidence, options: [.sortedKeys])
    print("TWINPANE_PREVIEW_CONDITIONS " + String(decoding: previewJSON, as: UTF8.self))
    guard failedPreviewChecks.isEmpty else {
        throw RingOwnedChecks.Failure.assertion(
            "Inactive ordered preview failed: " + failedPreviewChecks.joined(separator: ","))
    }
    if let carrier {
        let cancel = try await revealed(preview)
        let fixed = window.screen.fixedCoordinateSpace
        let expectedCancel = cancel.convert(CGPoint(x: cancel.bounds.midX, y: cancel.bounds.midY), to: fixed)
        // Transform only the test-owned carrier; production must never rotate it.
        for angle in [CGFloat.zero, CGFloat.pi, CGFloat.zero] {
            carrier.transform = CGAffineTransform(rotationAngle: angle)
            guard canvas.synchronizeDisplayBasis?() == true else {
                throw RingOwnedChecks.Failure.assertion("Preview carrier basis rejected")
            }
            let physical = panel.convert(panel.bounds, to: fixed)
            let cancelCenter = cancel.convert(CGPoint(x: cancel.bounds.midX, y: cancel.bounds.midY), to: fixed)
            let hit = carrier.convert(cancelCenter, from: fixed)
            guard abs(physical.minX - layout.initialFrame.minX) < 0.001,
                  abs(physical.minY - layout.initialFrame.minY) < 0.001,
                  abs(physical.width - layout.initialFrame.width) < 0.001,
                  abs(physical.height - layout.initialFrame.height) < 0.001,
                  abs(cancelCenter.x - expectedCancel.x) < 0.001,
                  abs(cancelCenter.y - expectedCancel.y) < 0.001,
                  window.hitTest(hit, with: nil) === cancel,
                  waiting() === preview, preview.card == nil else {
                throw RingOwnedChecks.Failure.assertion("Preview or cancel left the fixed canvas")
            }
        }
        print("TWINPANE_PASSIVE_CANVAS_HANDOFF_PASS preview=true cancel=true inverted=true realScene=false systemTouch=false")
    }
    preview.fixtureLayerUpdate(scene)
    await afterMain()
    guard layers() === panel, updates == 3 else { throw RingOwnedChecks.Failure.assertion("Unchanged layers churned") }
    candidates = []
    preview.fixtureLayerUpdate(scene)
    await afterMain()
    guard layers() == nil, panel.superview == nil, !entrance.isHidden, waiting() === preview else {
        throw RingOwnedChecks.Failure.assertion("Cleared contexts left stale content")
    }
    candidates = [UIView()]
    preview.fixtureLayerUpdate(scene)
    await afterMain()
    guard layers()?.subviews.first === candidates.first else {
        throw RingOwnedChecks.Failure.assertion("Replacement layers not mounted")
    }
    currentConfiguration = false // force rejection before presenter or settings submission
    scene.isActive = true
    preview.fixtureActivation(scene)
    await afterMain()
    await afterMain()
    guard released(), scene.removals == 1, scene.observer == nil, preview.card == nil,
          notice()?.text?.contains("no longer owns") == true, notice()?.isUserInteractionEnabled == false else {
        throw RingOwnedChecks.Failure.assertion("Invalid activation retained preview, observer or input")
    }
    preview.fixtureLayerUpdate(scene)
    let invalid = TPWaitingSceneFixture()
    let provisional = UIView()
    let retiring = try TPRuntimeFirstLaunch.beginFeedbackFixture(id, settings: settings,
        layout: layout, current: { true }, layers: { _ in [provisional] })
    try retiring.observeReturnedScene(invalid, bundleIdentifier: id)
    guard provisional.window === window else { throw RingOwnedChecks.Failure.assertion("Preview did not attach") }
    retiring.fixtureInvalidation(foreign)
    await afterMain()
    guard waiting() === retiring else { throw RingOwnedChecks.Failure.assertion("Foreign invalidation released ticket") }
    retiring.fixtureInvalidation(invalid)
    await afterMain()
    await afterMain()
    guard released(), invalid.removals == 1, provisional.window == nil,
          notice()?.text?.contains("应用窗口已失效") == true else {
        throw RingOwnedChecks.Failure.assertion("Exact invalidation left preview or omitted failure")
    }
    let failure = "The exact Scene.clientSettings.layers value was not an NSArray."
    TPRuntimeWindowHost.reportLaunchFailure(NSError(domain: "fixture", code: 17,
                                                    userInfo: [NSLocalizedDescriptionKey: failure]))
    await afterMain()
    guard let first = notice(), first.text?.contains(failure) == true, !first.isUserInteractionEnabled,
          !first.frame.isEmpty, released(), window.subviews.filter({ $0 === first }).count == 1 else {
        throw RingOwnedChecks.Failure.assertion("Failed launch required a tap or lost its actual error")
    }
    let sample = CGPoint(x: first.frame.midX, y: first.frame.midY)
    let below = window.hitTest(sample, with: nil)
    guard below !== first, below == nil || initial.contains(where: { below?.isDescendant(of: $0) == true || below === $0 }) || below === window else {
        throw RingOwnedChecks.Failure.assertion("New launch error owns a background hit")
    }
    let oldTicket = try reserve()
    let stale = try await revealed(oldTicket)
    stale.sendActions(for: .touchUpInside)
    guard released(), stale.superview == nil, oldTicket.waitingCompletion == nil else {
        throw RingOwnedChecks.Failure.assertion("Cancel did not clear exact ticket and restore the edge")
    }
    let next = try reserve()
    stale.sendActions(for: .touchUpInside)
    oldTicket.cancel()
    guard waiting() === next else { throw RingOwnedChecks.Failure.assertion("Stale cancel hit a successor") }
    do {
        // configurationIsCurrent=false stops this synthetic object before any native Scene call.
        try next.observeReturnedScene(NSObject(), bundleIdentifier: id)
        throw RingOwnedChecks.Failure.assertion("Invalid test configuration unexpectedly attached")
    } catch TPConfigurationError.invalid(let reason) {
        guard reason == "owned launch configuration changed before attachment" else { throw TPConfigurationError.invalid(reason) }
    }
    await afterMain()
    guard released(), let second = notice(), second !== first, first.superview == nil,
          second.text?.contains("before attachment") == true, !second.isUserInteractionEnabled,
          window.hitTest(sample, with: nil) === below, next.waitingCompletion == nil else {
        throw RingOwnedChecks.Failure.assertion("Asynchronous failure retained input or replaced a hit")
    }
    if let carrier {
        carrier.rejectWaitHit = true
        failedRelease = "none"
        let reserveNS = DispatchTime.now().uptimeNanoseconds
        let rejected = try reserve()
        await afterMain(0.65)
        let wakeNS = DispatchTime.now().uptimeNanoseconds
        guard clause(carrier.refused, "refused"), released(),
              clause(rejected.waitingCompletion == nil, "completion"),
              clause(notice()?.text?.contains("无法点击取消按钮") == true, "noticeText"),
              clause(notice()?.isUserInteractionEnabled == false, "noticePassive") else {
            let sampleNS = DispatchTime.now().uptimeNanoseconds
            let label = notice()
            print("TWINPANE_REJECT_FAILURE first=\(failedRelease) ticket=\(ObjectIdentifier(rejected)) reserveNS=\(reserveNS) refusedNS=\(carrier.refusedNS) wakeNS=\(wakeNS) sampleNS=\(sampleNS)")
            print("TWINPANE_REJECT_NOTICE label=\(viewID(label)) previous=\(label === second) text=\(String(reflecting: label?.text))")
            await afterMain()
            let nextLabel = notice()
            print("TWINPANE_REJECT_NEXT atNS=\(DispatchTime.now().uptimeNanoseconds) label=\(viewID(nextLabel)) previous=\(nextLabel === second) text=\(String(reflecting: nextLabel?.text))")
            throw RingOwnedChecks.Failure.assertion("Unreachable delayed cancel kept the gate or hid the reason")
        }
        print("TWINPANE_REJECT_PASS reserveNS=\(reserveNS) refusedNS=\(carrier.refusedNS) wakeNS=\(wakeNS)")
        carrier.rejectWaitHit = false
    }
    let inactive = TPWaitingSceneFixture()
    let underlay = UIView()
    let originalSceneID = window.windowScene.map { ObjectIdentifier($0) }
    let fixtureStartNS = DispatchTime.now().uptimeNanoseconds
    let started = ProcessInfo.processInfo.systemUptime
    let orphan = try TPRuntimeFirstLaunch.beginFeedbackFixture(id, settings: settings,
        layout: layout, current: { true }, layers: { _ in [underlay] })
    try orphan.observeReturnedScene(inactive, bundleIdentifier: id)
    guard layers()?.subviews.first === underlay, waiting() === orphan, button() == nil else {
        throw RingOwnedChecks.Failure.assertion("Registration missed initial layers or exposed feedback immediately")
    }
    let unclicked = try await revealed(orphan)
    if carrier == nil {
        await afterMain(4.6)
        guard notice() == nil, second.superview == nil, waiting() === orphan, button() === unclicked,
              window.hitTest(sample, with: nil) === below else {
            throw RingOwnedChecks.Failure.assertion("Expired failure required a tap or cancelled another wait")
        }
        let armNS = DispatchTime.now().uptimeNanoseconds
        let remaining = max(0, 10.35 - (ProcessInfo.processInfo.systemUptime - started))
        await afterMain(remaining)
        let wakeNS = DispatchTime.now().uptimeNanoseconds
        await afterMain()
        let sampleNS = DispatchTime.now().uptimeNanoseconds
        guard released(), clause(unclicked.superview == nil, "button"), clause(orphan.waitingCompletion == nil, "completion"),
              clause(inactive.removals == 1, "removals"), clause(inactive.observer == nil, "observer"),
              clause(underlay.window == nil, "underlay"),
              clause(notice()?.text?.contains("未及时取得应用窗口，已停止打开") == true, "noticeText"),
              clause(notice()?.isUserInteractionEnabled == false, "noticePassive") else {
            let endNS = DispatchTime.now().uptimeNanoseconds
            let uptime = ProcessInfo.processInfo.systemUptime - started
            let sceneID = window.windowScene.map { ObjectIdentifier($0) }
            let windows = window.windowScene?.windows ?? []
            let noticeWindows = windows.filter { candidate in
                candidate.subviews.contains { $0.accessibilityIdentifier == "TwinPane.launchError" }
            }
            print("TWINPANE_NO_TAP sample failed=\(failedRelease) ticket=\(ObjectIdentifier(orphan)) startNS=\(fixtureStartNS) armNS=\(armNS) remaining=\(remaining) wakeNS=\(wakeNS) sampleNS=\(sampleNS) endNS=\(endNS) uptime=\(uptime)")
            print("TWINPANE_NO_TAP state pending=\(waiting() === orphan) completion=\(orphan.waitingCompletion != nil) removals=\(inactive.removals) observer=\(inactive.observer != nil) button=\(viewID(unclicked.superview)) layers=\(viewID(underlay.window))")
            print("TWINPANE_NO_TAP host window=\(viewID(window)) sameScene=\(sceneID == originalSceneID) active=\(window.windowScene?.activationState == .foregroundActive) hidden=\(window.isHidden) canvas=\(viewID(canvas.window)) handles=\(viewID(handle.window)) stacks=\(windows.filter { $0.rootViewController is TPWindowStackController }.count) notice=\(viewID(notice())) noticeWindows=\(noticeWindows.map { viewID($0) })")
            throw RingOwnedChecks.Failure.assertion("Unclicked wait did not expire and release the edge")
        }
        let retry = try reserve()
        orphan.fixtureInvalidation(inactive)
        orphan.fixtureLayerUpdate(inactive)
        let fresh = try await revealed(retry)
        unclicked.sendActions(for: .touchUpInside)
        guard button() === fresh else { throw RingOwnedChecks.Failure.assertion("Old timeout consumed new wait") }
        fresh.sendActions(for: .touchUpInside)
        guard released() else { throw RingOwnedChecks.Failure.assertion("Retry could not release") }
    }
}

private final class A31CarrierFixture: UIWindow {
    var rejectWaitHit = false
    var refused = false
    var refusedNS: UInt64 = 0
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let original = super.hitTest(point, with: event)
        if rejectWaitHit, original?.accessibilityIdentifier == "TwinPane.cancelWait" {
            if !refused { refusedNS = DispatchTime.now().uptimeNanoseconds }
            refused = true
            return nil
        }
        return original
    }
}
private final class A31CanvasPan: UIPanGestureRecognizer {
    var sample = CGPoint.zero
    var travel = CGPoint.zero
    weak var measuredIn: UIView?
    override func location(in view: UIView?) -> CGPoint { measuredIn = view; return sample }
    override func velocity(in view: UIView?) -> CGPoint { .zero }
    override func translation(in view: UIView?) -> CGPoint { travel }
}

// Only render local synthetic rows, never a live app directory or a device screen.
@MainActor
private func renderDirectoryRows(in window: UIWindow, folder: URL) async throws {
    guard let parent = window.rootViewController else { throw RingOwnedChecks.Failure.assertion("Missing test host") }
    let preferences = try TPWindowPreferences(customRatioEnabled: false, ratioWeight: 17,
        customDampingEnabled: false, damping: 1, fourEdges: false)
    let records = ["示例日历", "星图旅行计划与路线收藏", "山间笔记"].enumerated().map { index, title in
        TPSettingsApplication(image: nil, title: title, bundleID: "demo.directory.\(index)", isSystem: false,
            isCustom: false, isEnabled: false, connection: .unconnected("示例"))
    }
    let store = try TPSettingsStore(preferences: preferences, applications: records, headerApplicationIDs: [])
    try store.apply(.setApplicationRatio(bundleID: records[0].bundleID, mode: .custom))
    try store.apply(.setOption(id: "tidyCustom", value: .flag(true)))
    guard let option = store.snapshot.options.first(where: { $0.id == "tidyCustom" }),
          case .toggle(true) = option.control else { throw RingOwnedChecks.Failure.assertion("Missing cleanup row") }
    for width: CGFloat in [320, 393] {
        let scale = max(0.85, width / 393)
        let sample = VStack(alignment: .leading, spacing: 20 * scale) {
            ForEach([true, false], id: \.self) { custom in
                TPSettingsGroupCard(title: custom ? "自定义" : "全局", scale: scale) {
                    ForEach(store.snapshot.applications.filter { $0.isCustom == custom }) { app in
                        TPSettingsApplicationRow(application: app, scale: scale, onAction: { _ in },
                            ratioPreferences: store.preferences, onLaunch: {})
                    }
                }
            }
            TPSettingsGroupCard(title: "其它", scale: scale) {
                TPSettingsOptionRow(option: option, scale: scale, onAction: { _ in })
            }
        }
        .padding(18 * scale)
        .frame(width: width, alignment: .leading)
        .background(TPSettingsPaint.background)
        .environment(\.colorScheme, .light)
        let host = UIHostingController(rootView: sample)
        if #available(iOS 16.4, *) { host.safeAreaRegions = [] }
        parent.addChild(host)
        let size = host.sizeThatFits(in: CGSize(width: width, height: 700))
        guard abs(size.width - width) < 0.5, size.height > 0 && size.height < 700 else {
            throw RingOwnedChecks.Failure.assertion("Rows overflowed at \(width): \(size)")
        }
        host.view.frame = CGRect(x: 0, y: 0, width: width, height: ceil(size.height))
        parent.view.addSubview(host.view)
        host.didMove(toParent: parent)
        defer {
            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
        }
        try await Task.sleep(nanoseconds: 160_000_000)
        host.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(bounds: host.view.bounds, format: format).pngData { context in
            host.view.layer.render(in: context.cgContext)
        }
        try image.write(to: folder.appendingPathComponent("directory-\(Int(width)).png"))
        print("TWINPANE_DIRECTORY_ROWS width=\(Int(width)) height=\(Int(host.view.bounds.height)) samples=3")
    }
}

// Static UI samples with the production layout and icons on a solid comparison material.
@MainActor
private func renderCarriers(in window: UIWindow, folder: URL) async throws {
    guard let parent = window.rootViewController else { throw RingOwnedChecks.Failure.assertion("Missing host") }
    let preferences = try TPWindowPreferences(customRatioEnabled: false, ratioWeight: 17,
        customDampingEnabled: false, damping: 1, fourEdges: false)
    let store = try TPSettingsStore(preferences: preferences, applications: [], headerApplicationIDs: [])
    let stack = TPWindowStackController()
    let owner = try TPRingSelectionOwner.initial(settings: store, stack: stack, minimum: 400, maximum: 800)
    let colors: [UIColor] = [.systemRed, .systemOrange, .systemGreen, .systemBlue, .systemPurple]
    let items = colors.map { color -> TPRingWindowItem in
        let image = UIGraphicsImageRenderer(size: CGSize(width: 48, height: 48)).image { _ in
            color.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 48, height: 48), cornerRadius: 11).fill()
        }
        return TPRingWindowItem(id: UUID(), bundleID: nil, title: nil, image: image)
    }
    for name in ["circle", "half", "quarter"] {
        try store.apply(.setOption(id: "carrierShape", value: .choice(name)))
        let ring = owner.ring
        ring.angleScale = 1
        let capture = ring.captureIcons()
        let rotations = owner.presentation.iconRotations(radians: capture.rotationRadians)
        let layout = TwinPaneRingItemLayout(radius: ring.radius, iconWidth: ring.iconWidth,
            localSweepDegrees: ring.tailDegree, distributedSweepDegrees: ring.tailDegree)
        let groups = ring.rebuildRanges(using: layout, itemCount: items.count)
        let icons = TwinPaneRingWindowIcons(items: items.map(TPRingItem.window), layout: layout, groups: groups) { item, i, angle, radius in
            ring.iconParameters(for: item, index: i, polarRadians: angle, polarRadius: radius, capture: capture,
                firstRotationRadians: rotations.first, counterRotationRadians: rotations.counter, mirrorX: 1, mirrorY: 1)
        }
        let view = TwinPaneRingInteractionLayer(material: Color(white: 0.77), ring: ring,
            angleScale: 1, ringCount: groups.count, scale: 1, dragState: .constant(owner.presentation.dragState),
            cachedDisplayMinimum: 400, orientationRawValue: 1, isRightEdge: true,
            registerHitRegion: { _ in }, icons: icons)
            .frame(width: 360, height: 360).background(Color(white: 0.96)).environment(\.colorScheme, .light)
        let host = UIHostingController(rootView: view)
        if #available(iOS 16.4, *) { host.safeAreaRegions = [] }
        parent.addChild(host)
        host.view.frame = CGRect(x: 0, y: 0, width: 360, height: 360)
        parent.view.addSubview(host.view)
        host.didMove(toParent: parent)
        defer {
            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
        }
        try await Task.sleep(nanoseconds: 160_000_000)
        host.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let png = UIGraphicsImageRenderer(bounds: host.view.bounds, format: format).pngData { context in
            host.view.layer.render(in: context.cgContext)
        }
        try png.write(to: folder.appendingPathComponent("carrier-\(name).png"))
        print("TWINPANE_CARRIER_IMAGE name=\(name) rings=\(groups.count) items=\(items.count)")
    }
    withExtendedLifetime(stack) {}
}

@MainActor
private func renderCarrierSettings(in window: UIWindow, folder: URL) async throws {
    guard let parent = window.rootViewController else { throw RingOwnedChecks.Failure.assertion("Missing host") }
    let preferences = try TPWindowPreferences(customRatioEnabled: false, ratioWeight: 17,
        customDampingEnabled: false, damping: 1, fourEdges: false)
    let store = try TPSettingsStore(preferences: preferences, applications: [], headerApplicationIDs: [])
    guard let option = store.snapshot.options.first(where: { $0.id == "carrierShape" }),
          case let .choices(selected, choices) = option.control,
          option.connection.isConnected, selected == "circle", choices.map(\.id) == ["circle", "half", "quarter"] else {
        throw RingOwnedChecks.Failure.assertion("Carrier setting controls or default changed")
    }
    for width: CGFloat in [320, 393] {
        let scale = max(0.85, width / 393)
        let sample = TPSettingsOptionRow(option: option, scale: scale, onAction: { _ in })
            .padding(.horizontal, 12 * scale).frame(width: width, alignment: .leading)
            .background(TPSettingsPaint.background).environment(\.colorScheme, .light)
        let host = UIHostingController(rootView: sample)
        if #available(iOS 16.4, *) { host.safeAreaRegions = [] }
        parent.addChild(host)
        let size = host.sizeThatFits(in: CGSize(width: width, height: 120))
        guard abs(size.width - width) < 0.5, size.height >= 44, size.height < 120 else {
            throw RingOwnedChecks.Failure.assertion("Carrier choices overflow at \(width): \(size)")
        }
        host.view.frame = CGRect(x: 0, y: 0, width: width, height: ceil(size.height))
        parent.view.addSubview(host.view)
        host.didMove(toParent: parent)
        defer { host.willMove(toParent: nil); host.view.removeFromSuperview(); host.removeFromParent() }
        try await Task.sleep(nanoseconds: 160_000_000)
        host.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat(); format.scale = 2
        let png = UIGraphicsImageRenderer(bounds: host.view.bounds, format: format).pngData { context in
            host.view.layer.render(in: context.cgContext)
        }
        try png.write(to: folder.appendingPathComponent("carrier-setting-\(Int(width)).png"))
        print("TWINPANE_CARRIER_SETTING width=\(Int(width)) height=\(Int(host.view.bounds.height)) choices=3")
    }
}

// Static samples of the production modifier, not a device recording or remote view.
@MainActor
private func renderMotionSamples() throws {
    let size = CGSize(width: 400, height: 800)
    let frame = CGRect(x: 60, y: 200, width: 240, height: 320)
    let entry = TPFloatingMotion.entered(from: CGPoint(x: 0.8, y: 0.75), barFraction: 0.15)
    let exit = TPFloatingMotion.withdrawn(to: CGPoint(x: 200, y: 30), barFraction: 0.15)
    let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let card = VStack(alignment: .leading, spacing: 12) {
        HStack {
            Circle().fill(Color.indigo).frame(width: 28, height: 28)
            Text("TwinPane").font(.headline).foregroundStyle(.black)
            Spacer()
        }
        RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [.indigo, .mint],
            startPoint: .topLeading, endPoint: .bottomTrailing)).frame(height: 106)
        ForEach(0..<3, id: \.self) { i in
            HStack {
                Circle().fill(Color.indigo.opacity(0.18)).frame(width: 28, height: 28)
                Capsule().fill(Color.indigo.opacity(0.35)).frame(width: CGFloat(148 - i * 22), height: 9)
            }
        }
    }
    .padding(16)
    .frame(width: frame.width, height: frame.height)
    .background(Color.white, in: RoundedRectangle(cornerRadius: 22))
    .position(x: frame.midX, y: frame.midY)
    .frame(width: size.width, height: size.height)
    let fractions: [CGFloat] = [0.9, 0.72, 0.5, 0.25, 0.1, 0, 0.1, 0.25, 0.5, 0.72, 0.9]
    for (index, fraction) in fractions.enumerated() {
        var projection = TPFloatingProjection(motion: index <= 5 ? entry : exit,
                                              frame: frame, canvas: size, finalScale: 0.5)
        projection.animatableData = fraction
        var baseline = BaselineProjection(motion: index <= 5 ? entry : exit,
                                          frame: frame, canvas: size, finalScale: 0.5)
        baseline.animatableData = fraction
        let oldRenderer = ImageRenderer(content: card.modifier(baseline))
        let flat = RoundedRectangle(cornerRadius: 22).fill(Color.white)
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
            .frame(width: size.width, height: size.height)
        let flatRenderer = ImageRenderer(content: flat.modifier(baseline))
        oldRenderer.scale = 1
        flatRenderer.scale = 1
        guard let oldPNG = oldRenderer.uiImage?.pngData(), let flatPNG = flatRenderer.uiImage?.pngData() else {
            throw RingOwnedChecks.Failure.assertion("Motion control missing")
        }
        try oldPNG.write(to: folder.appendingPathComponent("baseline-\(index).png"))
        try flatPNG.write(to: folder.appendingPathComponent("flat-\(index).png"))
        let renderer = ImageRenderer(content: card.modifier(projection))
        renderer.scale = 1
        guard let data = renderer.uiImage?.pngData() else {
            throw RingOwnedChecks.Failure.assertion("SwiftUI frame \(index) missing")
        }
        try data.write(to: folder.appendingPathComponent("motion-\(index).png"))
    }
    print("TWINPANE_SAMPLED_FRAMES count=\(fractions.count) kind=SwiftUI_fixture")
}

// Same-run negative control, test harness only.
private struct BaselineProjection: AnimatableModifier {
    let motion: TPFloatingMotion
    let frame: CGRect
    let canvas: CGSize
    let finalScale: CGFloat
    var animatableData: CGFloat

    init(motion: TPFloatingMotion, frame: CGRect, canvas: CGSize, finalScale: CGFloat) {
        self.motion = motion
        self.frame = frame
        self.canvas = canvas
        self.finalScale = finalScale
        // A mounted card looks unchanged but seeds the first admission at 1.
        if case .entered = motion { animatableData = 0 } else { animatableData = 1 }
    }

    var progress: CGFloat { motion == .mounted ? 0 : animatableData }
    var scale: CGSize {
        let width = max(0, 1 - progress)
        switch motion {
        case .mounted: return CGSize(width: 1, height: 1)
        case .entered(_, let bar):
            return CGSize(width: max(bar, pow(width, 1.1)), height: width)
        case .withdrawn(_, let bar):
            return CGSize(width: max(bar / finalScale, pow(width, 1.5)),
                          height: pow(width, pow(finalScale, 0.7)))
        }
    }
    var blur: CGFloat { min(20, max(0, 60 * progress)) }
    var offset: CGSize {
        let point: CGPoint
        switch motion {
        case .mounted: return .zero
        case .entered(let origin, _):
            guard let origin else { return .zero }
            point = CGPoint(x: origin.x * canvas.width, y: origin.y * canvas.height)
        case .withdrawn(let target, _):
            point = target ?? CGPoint(x: canvas.width / 2, y: 0)
        }
        return CGSize(width: (point.x - frame.midX) * progress,
                      height: (point.y - frame.midY) * progress)
    }
    // Subtracting the interpolated offset from the moving anchor cancels
    // its travel. Scale around the card center, then translate exactly once.
    var anchor: UnitPoint {
        guard canvas.width > 0, canvas.height > 0 else { return .center }
        return UnitPoint(x: frame.midX / canvas.width, y: frame.midY / canvas.height)
    }

    func body(content: Content) -> some View {
        let factors = scale
        return content
            .blur(radius: blur, opaque: false)
            .scaleEffect(x: factors.width, y: factors.height, anchor: anchor)
            .offset(offset)
    }
}

// Independent endpoint check: the image renderer cannot host a live UIView.
// Use only a local child controller. No screen capture or external scenes.
@MainActor
private func checkHostedContent(in window: UIWindow) async throws {
    guard let parent = window.rootViewController else {
        throw RingOwnedChecks.Failure.assertion("No test container")
    }
    let native = UIView()
    native.backgroundColor = .systemTeal
    let card = try TPCardViewController(contentView: native, configuration: [
        "referenceWidth":393,"referenceHeight":702,
        "availableX":0,"availableY":0,"availableWidth":393,"availableHeight":852,
        "initialX":80,"initialY":140,"initialWidth":196.5,"initialHeight":351,
        "cornerRadius":12,"gestureWidth":16,"fourEdges":true,"splitCorners":true,
        "minimumScale":0.1,"maximumScale":2,"springDamping":1.1] as NSDictionary)
    parent.addChild(card)
    let root: UIView = card.view
    parent.view.addSubview(root)
    card.didMove(toParent: parent)
    defer {
        card.willMove(toParent: nil)
        card.closeSceneHost()
        root.removeFromSuperview()
        card.removeFromParent()
    }
    // No animation requested. Separate publications by a UI update, rather than
    // coalescing them on one call stack. This is not a timing measurement.
    var originalCanvas: TPNativeCanvasView?
    for phase in 0..<4 {
        switch phase {
        case 1: card.presentFloating(from: CGPoint(x: 0.8, y: 0.75))
        case 2: card.withdrawFloating()
        case 3: card.presentFloating(from: CGPoint(x: 0.3, y: 0.45))
        default: break
        }
        try await Task.sleep(nanoseconds: 120_000_000)
        root.layoutIfNeeded()
        guard let canvas = native.superview as? TPNativeCanvasView,
              native.window === window, native.isDescendant(of: root),
              card.viewIfLoaded === root, !native.bounds.isEmpty,
              card.floatingWithdrawn == (phase == 2) else {
            throw RingOwnedChecks.Failure.assertion("Live content lost at endpoint \(phase)")
        }
        if phase == 0 { originalCanvas = canvas }
        guard canvas === originalCanvas else {
            throw RingOwnedChecks.Failure.assertion("Canvas replaced at endpoint \(phase)")
        }
        let point = CGPoint(x: 178.25, y: 315.5)
        guard (root.hitTest(point, with: nil) != nil) == (phase != 2) else {
            throw RingOwnedChecks.Failure.assertion("Wrong hit at endpoint \(phase)")
        }
        print("TWINPANE_LOCAL_CARD endpoint=\(phase) sameCanvas=true hit=\(phase != 2)")
    }
}

// Exercise the mounted card's actual SwiftUI layout and UIViewRepresentable controls.
@MainActor
private func checkLaunchBanner(in window: UIWindow) async throws {
    guard let parent = window.rootViewController else { throw RingOwnedChecks.Failure.assertion("No parent") }
    let stack = TPWindowStackController()
    parent.addChild(stack)
    stack.view.frame = parent.view.bounds
    parent.view.addSubview(stack.view)
    stack.didMove(toParent: parent)
    defer {
        stack.willMove(toParent: nil)
        stack.view.removeFromSuperview()
        stack.removeFromParent()
    }
    let preferences = try TPWindowPreferences(customRatioEnabled: false, ratioWeight: 18,
        customDampingEnabled: false, damping: 1.1, fourEdges: true)
    let config = try TPRuntimeLaunchConfiguration.make(preferences: preferences, orientation: 1,
        screenBounds: window.screen.bounds, canvasBounds: stack.view.bounds)
    let app = TPSettingsApplication(image: nil, title: "Local", bundleID: "test.window",
        isSystem: false, isCustom: false, isEnabled: false, connection: .connected)
    let card = try TPCardViewController(checkingApplication: app, configuration: config, asIcon: false)
    try stack.addCard(card)
    let root = card.view as! TPCardRootView
    func descendant<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        for child in view.subviews {
            if let result = child as? T { return result }
            if let result = descendant(type, in: child) { return result }
        }
        return nil
    }
    func settle() async throws {
        try await Task.sleep(nanoseconds: 200_000_000)
        window.layoutIfNeeded()
        root.layoutIfNeeded()
    }
    let token = UUID()
    card.checkActivity(.launching(token))
    let start = ProcessInfo.processInfo.systemUptime
    card.scheduleLaunchNotice()
    try await settle()
    guard card.checkedNotice == nil, descendant(UIButton.self, in: root) == nil,
          let canvas = descendant(TPNativeCanvasView.self, in: root),
          let native = canvas.subviews.first, native.window === window else {
        throw RingOwnedChecks.Failure.assertion("Unexpected early feedback or missing live canvas")
    }
    while card.checkedNotice == nil && ProcessInfo.processInfo.systemUptime - start < 18 {
        try await settle()
    }
    try await settle()
    guard card.checkedNotice?.phase == .confirmation, let region = root.hitRegion,
          let button = descendant(UIButton.self, in: root), button.window === window,
          button.accessibilityIdentifier == "TwinPane.launch.remove", button.bounds.height >= 44,
          button.bounds.width >= 44 else { throw RingOwnedChecks.Failure.assertion("Missing timed button or hit region") }
    // The gesture surface is keyed by epoch and may detach on withdrawal.
    // Keep the exact original button center in this UIWindow instead.
    guard region.window === window else { throw RingOwnedChecks.Failure.assertion("Detached initial banner region") }
    let area = button.convert(button.bounds, to: region)
    let center = CGPoint(x: area.midX, y: area.midY)
    let corners = [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY),
                   CGPoint(x: area.minX, y: area.maxY), CGPoint(x: area.maxX, y: area.maxY)]
    func hit(_ local: CGPoint) -> UIView? { window.hitTest(region.convert(local, to: window), with: nil) }
    let rect = region.contentPath.boundingBoxOfPath
    let top = CGPoint(x: rect.midX, y: rect.minY - 6)
    let bottom = CGPoint(x: rect.midX, y: rect.maxY + 6)
    let label = CGPoint(x: rect.midX - 35, y: center.y)
    // Report every predicate from the same samples, even when a different one fails first.
    var failures: [String] = []
    func expect(_ name: String, _ ok: Bool) {
        if !ok { failures.append(name) }
        print("TWINPANE_BANNER_CHECK \(name)=\(ok)")
    }
    let elapsed = ProcessInfo.processInfo.systemUptime - start
    for (i, point) in corners.enumerated() {
        expect("corner\(i).path", region.contentPath.contains(point))
        expect("corner\(i).inset", rect.insetBy(dx: 2, dy: 2).contains(point))
    }
    let originInside = region.contentPath.contains(rect.origin)
    expect("origin.excluded", !originInside)
    expect("top.edge", region.edgePath.contains(top))
    expect("bottom.edge", region.edgePath.contains(bottom))
    do {
        let centerHit = hit(center), labelHit = hit(label)
        let topHit = hit(top), bottomHit = hit(bottom)
        let zeroHit = root.hitTest(.zero, with: nil)
        expect("center.button", centerHit === button)
        expect("label.native", labelHit === native)
        expect("top.clear", topHit !== button)
        expect("bottom.clear", bottomHit !== button)
        expect("zero.clear", zeroHit == nil)
        let zero = region.convert(CGPoint.zero, from: root)
        let inCanvas = canvas.convert(label, from: region)
        print("TWINPANE_BANNER_LAYOUT elapsed=\(elapsed) area=\(area) rect=\(rect) top=\(top) bottom=\(bottom) zero=\(zero) zeroEdge=\(region.edgePath.contains(zero)) zeroContent=\(region.contentPath.contains(zero))")
        print("TWINPANE_BANNER_LABEL point=\(inCanvas) inside=\(canvas.point(inside: inCanvas, with: nil)) parent=\(labelHit === parent.view) stack=\(labelHit === stack.view) canvas=\(labelHit === canvas) mounted=\(native.superview === canvas) inWindow=\(native.window === window)")
        let settings = try TPWindowConfiguration(config)
        let radius = settings.cornerRadius * rect.width / settings.referenceSize.width
        let reference = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        let swiftUI = Path(region.contentPath)
        // Compare the old SwiftUI path, the production path and the actual mounted canvas.
        let previous = RoundedRectangle(cornerRadius: radius, style: .circular).path(in: rect)
        for d: CGFloat in [0, 1, 10] {
            let p = CGPoint(x: rect.minX + d, y: rect.minY + d)
            let inside = d == 0 ? originInside : region.contentPath.contains(p)
            print("TWINPANE_BANNER_PATH offset=\(Int(d)) radius=\(radius) swiftUI=\(swiftUI.contains(p)) cg=\(inside) bezier=\(reference.contains(p)) old=\(previous.contains(p)) oldCG=\(previous.cgPath.contains(p))")
            for i in 0..<4 {
                let point = CGPoint(x: i % 2 == 0 ? rect.minX + d : rect.maxX - d,
                                    y: i < 2 ? rect.minY + d : rect.maxY - d)
                let actual = region.contentPath.contains(point)
                let mounted = canvas.point(inside: canvas.convert(point, from: region), with: nil)
                let expected = d == 10
                let edge = region.edgePath.contains(point)
                let valid = actual == expected && mounted == expected && reference.contains(point) == expected &&
                    previous.cgPath.contains(point) == expected && region.contains(point) == (edge || expected)
                let key = "curve.\(i).\(Int(d))"
                if !valid { failures.append(key) }
                print("TWINPANE_CURVE \(key) actual=\(actual) canvas=\(mounted) expected=\(expected) pass=\(valid)")
            }
        }
    }
    card.checkSceneEvent(token, state: 1)
    try await settle()
    let next = descendant(UIButton.self, in: root)
    let bannerPoint = region.convert(center, to: window)
    let nextHit = window.hitTest(bannerPoint, with: nil)
    expect("phase.content", card.checkedNotice?.phase == .content)
    expect("phase.visible", next != nil)
    expect("phase.replaced", next != nil && next !== button)
    expect("phase.hit", next != nil && nextHit === next)
    card.withdrawFloating()
    try await settle()
    expect("hidden.absent", descendant(UIButton.self, in: root) == nil)
    expect("hidden.clear", root.hitTest(root.convert(bannerPoint, from: window), with: nil) == nil)
    card.presentFloating(from: nil)
    try await settle()
    expect("restored.visible", descendant(UIButton.self, in: root) != nil)
    card.checkSceneEvent(token, transaction: nil)
    try await settle()
    expect("ready.running", card.floatingActivity == .running)
    expect("ready.absent", descendant(UIButton.self, in: root) == nil)
    expect("ready.canvas", native.superview === canvas)
    expect("ready.window", native.window === window)
    let readyHit = window.hitTest(bannerPoint, with: nil)
    expect("ready.hit", readyHit === native)
    let current = root.hitRegion
    let actual = readyHit.map { String(reflecting: type(of: $0)) } ?? "nil"
    let nativePoint = native.convert(bannerPoint, from: window)
    print("TWINPANE_BANNER_RETURN sameRegion=\(current === region) oldAttached=\(region.window === window) currentAttached=\(current?.window === window) exact=\(readyHit === native) point=\(bannerPoint) nativePoint=\(nativePoint) inside=\(native.bounds.contains(nativePoint)) actual=\(actual)")
    try stack.removeCard(card)
    expect("retired.card", card.isRetired)
    expect("retired.root", root.superview == nil)
    expect("retired.native", native.superview == nil)
    guard failures.isEmpty else {
        throw RingOwnedChecks.Failure.assertion("Launch banner failed checks: \(failures.joined(separator: ","))")
    }
    print("TWINPANE_FEEDBACK_HIT_PASS timer=main button=true content=true sameCanvas=true simulatedScene=true")
}

// Real cards in one UIWindow. Only the private Scene, action type and presentation
// objects are simulated. No incoming service request is captured in the simulator.
@MainActor
private func checkOwnedDestination(in window: UIWindow) async throws {
    guard let parent = window.rootViewController else { throw RingOwnedChecks.Failure.assertion("No host") }
    let stack = TPWindowStackController()
    parent.addChild(stack)
    stack.view.frame = parent.view.bounds
    parent.view.addSubview(stack.view)
    stack.didMove(toParent: parent)
    defer {
        stack.willMove(toParent: nil)
        stack.view.removeFromSuperview()
        stack.removeFromParent()
    }
    var checks = 0
    func expect(_ value: Bool, _ label: String) throws {
        guard value else { throw RingOwnedChecks.Failure.assertion("destination: \(label)") }
        checks += 1
        print("TWINPANE_DESTINATION_CASE \(label)")
    }
    let nativeErrors = ["unsupported-action": 11, "active-without-hosting": 8,
        "not-active-presenter": 8, "presenter-scene-changed": 8, "scene-invalid": 3,
        "scene-inactive": 3, "content-pending": 3, "client-changed": 3,
        "wrong-action-instance": 9, "reentrant-owner-change": 12]
    func reject(_ label: String, _ operation: () throws -> Void) throws {
        do { try operation() }
        catch TPConfigurationError.invalid where nativeErrors[label] == nil {
            try expect(true, label); return
        }
        catch let error as NSError where error.domain == "com.twinpane.native.scene-host" &&
            nativeErrors[label] == error.code {
            try expect(true, label); return
        }
        throw RingOwnedChecks.Failure.assertion("Unexpectedly accepted \(label)")
    }
    let preferences = try TPWindowPreferences(customRatioEnabled: false, ratioWeight: 18,
        customDampingEnabled: false, damping: 1.1, fourEdges: true)
    let config = try TPRuntimeLaunchConfiguration.make(preferences: preferences, orientation: 1,
        screenBounds: window.bounds, canvasBounds: window.bounds)
    let id = "demo.destination"
    let app = TPSettingsApplication(image: nil, title: id, bundleID: id, isSystem: false,
        isCustom: false, isEnabled: false, connection: .connected)
    func mount(_ scene: TPActionSceneFixture) throws -> TPCardViewController {
        try stack.beginSceneMount(scene)
        defer { stack.finishSceneMount(scene) }
        scene.clientBundle = id
        scene.isValid = true
        scene.isActive = true
        scene.contentState = 2
        scene.listed = true
        scene.hosting = true
        let native = try scene.makeTestHost()
        let card = try TPCardViewController(checkingApplication: app, configuration: config,
            asIcon: false, checkingHost: native)
        try stack.addCard(card)
        card.checkActivity(.running)
        return card
    }
    let first = TPActionSceneFixture(), second = TPActionSceneFixture()
    try stack.beginSceneMount(first)
    try reject("reentrant-mount") { try stack.beginSceneMount(first) }
    stack.finishSceneMount(first)
    let a = try mount(first), b = try mount(second)
    try reject("already-mounted") { try stack.beginSceneMount(first) }
    try await Task.sleep(nanoseconds: 150_000_000)
    let action = NSObject()
    var current = true, replies = 0
    // Every call to this helper represents a separate request unless the producer
    // explicitly supplies the same live object for another preparation attempt.
    func prepare(_ scene: TPActionSceneFixture, _ card: TPCardViewController,
                 _ payload: NSObject, request: NSObject = NSObject()) throws -> @MainActor () throws -> Void {
        try TPRuntimeWindowHost.prepareOnce(for: request) {
            try stack.prepareOwnedAction(payload, scene: scene, cardID: card.floatingID,
                bundleID: id, in: window, whileCurrent: { current }, onSceneUpdate: { replies += 1 })
        }
    }
    try reject("same-bundle-wrong-card") { _ = try prepare(first, b, action) }
    try reject("unheld-scene") { _ = try prepare(TPActionSceneFixture(), a, action) }
    let stale = try prepare(first, a, action)
    current = false
    try reject("owner-changed") { try stale() }
    current = true
    try reject("stale-retry") { try stale() }
    try reject("unsupported-action") { try prepare(first, a, NSString(string: "test"))() }
    first.hosting = false
    try reject("active-without-hosting") { try prepare(first, a, action)() }
    first.hosting = true
    first.listed = false
    try reject("not-active-presenter") { try prepare(first, a, action)() }
    first.listed = true
    first.wrongPresenter = true
    try reject("presenter-scene-changed") { try prepare(first, a, action)() }
    first.wrongPresenter = false
    first.isValid = false
    try reject("scene-invalid") { try prepare(first, a, action)() }
    first.isValid = true
    first.isActive = false
    try reject("scene-inactive") { try prepare(first, a, action)() }
    first.isActive = true
    first.contentState = 1
    try reject("content-pending") { try prepare(first, a, action)() }
    first.contentState = 2
    first.clientBundle = "demo.changed"
    try reject("client-changed") { try prepare(first, a, action)() }
    first.clientBundle = id
    first.rejectReadback = true
    try reject("wrong-action-instance") { try prepare(first, a, action)() }
    first.rejectReadback = false
    first.duringReadback = { current = false }
    try reject("reentrant-owner-change") { try prepare(first, a, action)() }
    first.duringReadback = nil
    current = true
    try expect(first.submissions == 0 && second.submissions == 0, "no-submit-on-rejection")
    let submit = try prepare(first, a, action)
    let concurrent = try prepare(first, a, action)
    try submit()
    try expect(first.submissions == 1 && first.delivered === action && replies == 0 &&
        second.submissions == 0, "exact-delivery")
    try reject("duplicate-commit") { try submit() }
    try reject("parallel-submission") { try concurrent() }
    guard let reply = first.reply else { throw RingOwnedChecks.Failure.assertion("Missing Scene block") }
    reply()
    reply()
    try await Task.sleep(nanoseconds: 30_000_000)
    try expect(replies == 1 && first.submissions == 1, "duplicate-reply")
    let delayed = try prepare(first, a, action)
    try prepare(first, a, action)()
    reply()
    try await Task.sleep(nanoseconds: 30_000_000)
    try reject("old-reply-during-new-flight") { _ = try prepare(first, a, action) }
    guard let late = first.reply else { throw RingOwnedChecks.Failure.assertion("Missing delayed reply") }
    try stack.removeCard(a)
    let replacement = try mount(first)
    try await Task.sleep(nanoseconds: 150_000_000)
    try reject("retired-card-same-scene") { try delayed() }
    try reject("old-card-id") { _ = try prepare(first, a, action) }
    late()
    try await Task.sleep(nanoseconds: 30_000_000)
    try expect(replies == 1 && first.submissions == 2 && second.submissions == 0,
        "no-late-reply-to-successor")
    try prepare(second, b, action)()
    try expect(second.submissions == 1 && second.delivered === action && first.submissions == 2,
        "second-window-independent")
    first.reply = nil
    second.reply = nil
    try stack.removeCard(replacement)
    try stack.removeCard(b)

    // Direct native gate coverage: mutate only after the first full validation.
    // These stand-ins do not establish private Scene or incoming-result semantics.
    let destination = TPActionSceneFixture()
    func resetNativeDestination() {
        destination.clientBundle = id
        destination.isValid = true
        destination.isActive = true
        destination.contentState = 2
        destination.listed = true
        destination.hosting = true
        destination.wrongPresenter = false
        destination.rejectReadback = false
        destination.duringReadback = nil
        destination.delivered = nil
        destination.reply = nil
    }
    resetNativeDestination()
    let native = try destination.makeTestHost()
    defer {
        destination.reply = nil
        native.close()
    }
    func rejectNativeGate(_ label: String, code: Int, gate: () -> Bool) throws {
        resetNativeDestination()
        defer { resetNativeDestination() }
        let before = destination.submissions
        var gateCalls = 0, localReplies = 0
        do {
            try native.submit(action: action, to: destination, bundleID: id, beforeSubmission: {
                gateCalls += 1
                return gate()
            }, completion: { localReplies += 1 })
        } catch let error as NSError where error.domain == "com.twinpane.native.scene-host" &&
            error.code == code {
            try expect(gateCalls == 1 && destination.submissions == before &&
                destination.delivered == nil && destination.reply == nil && localReplies == 0, label)
            return
        }
        throw RingOwnedChecks.Failure.assertion("Unexpectedly dispatched native gate case: \(label)")
    }
    try rejectNativeGate("native-post-gate-hosting", code: 8) {
        destination.hosting = false
        return true
    }
    try rejectNativeGate("native-post-gate-inactive", code: 3) {
        destination.isActive = false
        return true
    }
    try rejectNativeGate("native-post-gate-invalid", code: 3) {
        destination.isValid = false
        return true
    }
    try rejectNativeGate("native-post-gate-client-changed", code: 3) {
        destination.clientBundle = "demo.changed.after-gate"
        return true
    }
    try rejectNativeGate("native-post-gate-presenter-changed", code: 8) {
        destination.wrongPresenter = true
        return true
    }
    try rejectNativeGate("native-gate-rejected", code: 12) {
        destination.hosting = false
        return false
    }
    resetNativeDestination()
    let before = destination.submissions
    var gateCalls = 0, localReplies = 0
    try native.submit(action: action, to: destination, bundleID: id, beforeSubmission: {
        gateCalls += 1
        return true
    }, completion: { localReplies += 1 })
    try expect(gateCalls == 1 && destination.submissions == before + 1 &&
        destination.delivered === action && destination.reply != nil && localReplies == 0,
        "native-gate-admitted-dispatch")
    guard let localReply = destination.reply else {
        throw RingOwnedChecks.Failure.assertion("Missing local native Scene callback")
    }
    localReply()
    try expect(localReplies == 1 && destination.submissions == before + 1,
        "native-local-callback")
    resetNativeDestination()

    // Same live producer request, even when a different card or resolver is offered.
    func duplicate(_ label: String, _ operation: () throws -> Void) throws {
        do { try operation() }
        catch TPRuntimeWindowHost.ActionRequestError.duplicateRequest {
            try expect(true, label)
            return
        }
        throw RingOwnedChecks.Failure.assertion("Expected duplicate request for \(label)")
    }
    let sceneA = TPActionSceneFixture(), sceneB = TPActionSceneFixture()
    let cardA = try mount(sceneA), cardB = try mount(sceneB)
    try await Task.sleep(nanoseconds: 150_000_000)
    let same = NSMutableString(string: "request"), different = NSMutableString(string: "request")
    try expect(same !== different && same.isEqual(different), "request-equal-distinct")
    let initialReplies = replies
    let send = try prepare(sceneA, cardA, action, request: same)
    try duplicate("request-before-submit") { _ = try prepare(sceneA, cardA, action, request: same) }
    try duplicate("request-other-destination") { _ = try prepare(sceneB, cardB, NSObject(), request: same) }
    try send()
    guard let firstReply = sceneA.reply else { throw RingOwnedChecks.Failure.assertion("Missing request reply") }
    firstReply()
    try await Task.sleep(nanoseconds: 30_000_000)
    try expect(replies == initialReplies + 1 && sceneA.submissions == 1 && sceneB.submissions == 0,
        "request-first-only")
    try duplicate("request-after-reply") { _ = try prepare(sceneA, cardA, action, request: same) }
    try prepare(sceneA, cardA, action, request: different)()
    try expect(sceneA.submissions == 2 && sceneA.delivered === action, "request-independent-same-action")
    guard let retiredReply = sceneA.reply else { throw RingOwnedChecks.Failure.assertion("Missing retire reply") }
    try stack.removeCard(cardA)
    let successor = try mount(sceneA)
    try await Task.sleep(nanoseconds: 150_000_000)
    try duplicate("request-after-remount") { _ = try prepare(sceneA, successor, action, request: different) }
    retiredReply()
    try await Task.sleep(nanoseconds: 30_000_000)
    try expect(replies == initialReplies + 1 && sceneA.submissions == 2, "request-retired-reply")
    let reentrant = NSObject()
    var nested = false
    _ = try TPRuntimeWindowHost.prepareOnce(for: reentrant) {
        do { _ = try prepare(sceneB, cardB, action, request: reentrant) }
        catch TPRuntimeWindowHost.ActionRequestError.duplicateRequest { nested = true }
        return { }
    }
    try expect(nested && sceneB.submissions == 0, "request-reentrant-resolver")
    let refused = NSObject()
    try reject("request-initial-rejection") { _ = try prepare(sceneA, cardB, action, request: refused) }
    try duplicate("request-no-retarget-after-error") { _ = try prepare(sceneB, cardB, action, request: refused) }
    let unavailable = NSObject()
    try reject("request-facade-without-host") {
        _ = try TPRuntimeWindowHost.prepareOwnedAction(action, for: unavailable, to: sceneA,
            cardID: successor.floatingID, bundleID: id, onSceneUpdate: {})
    }
    try duplicate("request-facade-duplicate") {
        _ = try TPRuntimeWindowHost.prepareOwnedAction(action, for: unavailable, to: sceneB,
            cardID: cardB.floatingID, bundleID: id, onSceneUpdate: {})
    }
    weak var released: NSObject?
    try autoreleasepool {
        let temporary = NSObject()
        released = temporary
        _ = try prepare(sceneB, cardB, action, request: temporary)
    }
    try expect(released == nil && sceneB.submissions == 0 && sceneA.submissions == 2,
        "request-no-strong-retention")
    sceneA.reply = nil
    try stack.removeCard(successor)
    try stack.removeCard(cardB)
    print("TWINPANE_OWNED_DESTINATION_PASS checks=\(checks) simulatedScene=true")
}

@MainActor
private func checkInitialCompletionRouting() async throws -> Int {
    let count: Int = try await withCheckedThrowingContinuation { continuation in
        TPCheckInitialCompletionRouting { count, failure in
            if let failure {
                continuation.resume(throwing: RingOwnedChecks.Failure.assertion("Initial callback: \(failure) [\(count)]"))
            } else {
                continuation.resume(returning: Int(count))
            }
        }
    }
    guard count == 26 else { throw RingOwnedChecks.Failure.assertion("Initial callback coverage: \(count)") }
    print("TWINPANE_INITIAL_COMPLETION_PASS checks=26 substitutedSettings=true systemSuccess=false")
    return count
}


// Actual UIButton target/action and public UIKit layering. No system Scene or
// application launch is substituted into these checks.
@MainActor
private func checkEntryOwnerControl(in window: UIWindow) async throws -> Int {
    var checks = 0
    func expect(_ condition: Bool, _ name: String) throws {
        guard condition else { throw RingOwnedChecks.Failure.assertion("Entry owner: \(name)") }
        checks += 1
    }
    guard let parent = window.rootViewController else {
        throw RingOwnedChecks.Failure.assertion("Entry owner test needs a UIKit window")
    }
    let canvas = TPWindowStackView(frame: parent.view.bounds)
    parent.view.addSubview(canvas)
    defer { canvas.removeFromSuperview() }
    let entry = TPRuntimeEntryHandle(frame: CGRect(x: 12, y: 60, width: 48, height: 48))
    canvas.addSubview(entry)
    var actions = 0
    var exactControl = true
    entry.requestPresentation = { sender in
        exactControl = exactControl && sender === entry
        actions += 1
    }
    defer { entry.requestPresentation = nil }
    try expect(entry.window === window, "entry is attached to the test window")
    try expect(entry.allControlEvents.contains(.touchUpInside), "real touchUpInside target is registered")
    entry.sendActions(for: .touchUpInside)
    try expect(actions == 1 && exactControl, "tap delivers this exact control once")
    entry.sendActions(for: .touchUpInside)
    try expect(actions == 2 && exactControl, "next tap reuses the same entry")
    try expect(canvas.hitTest(entry.center, with: nil) === entry, "entry owns its visible point")
    let cover = UIView(frame: canvas.bounds)
    canvas.addSubview(cover)
    try expect(canvas.hitTest(entry.center, with: nil) === entry, "adding content preserves entry order")
    canvas.settingsLayer = cover
    canvas.preserveEntryOrder()
    try expect(canvas.hitTest(entry.center, with: nil) === cover, "directory layer owns input while displayed")
    canvas.settingsLayer = nil
    cover.removeFromSuperview()
    canvas.preserveEntryOrder()
    try expect(canvas.hitTest(entry.center, with: nil) === entry, "closing layer releases entry input")
    entry.sendActions(for: .touchUpInside)
    try expect(actions == 3, "entry can reopen after layer dismissal")
    entry.constrainToCanvas(translation: CGPoint(x: 100_000, y: 100_000))
    let area = canvas.bounds.inset(by: canvas.safeAreaInsets).insetBy(dx: 8, dy: 8)
    try expect(entry.frame.maxX <= area.maxX && entry.frame.maxY <= area.maxY,
               "drag projection stays within right and bottom bounds")
    entry.constrainToCanvas(translation: CGPoint(x: -100_000, y: -100_000))
    try expect(entry.frame.minX >= area.minX && entry.frame.minY >= area.minY,
               "drag projection stays within left and top bounds")
    let callsBefore = actions
    entry.requestPresentation = nil
    entry.sendActions(for: .touchUpInside)
    try expect(actions == callsBefore, "unbound control cannot reuse an old callback")

    // This is the production request function. False leases must be rejected
    // before active-window resolution or private directory enumeration.
    var deliveries = 0
    var rejectedOnMain = false
    var code: Int?
    TPRuntimeSettingsEntry.requestPresentation(whileCurrent: { false }) { error in
        deliveries += 1
        code = error?.code
        rejectedOnMain = Thread.isMainThread
    }
    try expect(deliveries == 1 && code == 4 && rejectedOnMain,
               "expired lease rejects exactly once on main")
    TPRuntimeSettingsEntry.requestPresentation(whileCurrent: { false }) { error in
        deliveries += 1
        code = error?.code
    }
    try expect(deliveries == 2 && code == 4,
               "rejected entry does not reserve the global in-flight slot")

    let delivery: (Int?, Bool) = await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            TPRuntimeSettingsEntry.requestPresentation(whileCurrent: { false }) { error in
                continuation.resume(returning: (error?.code, Thread.isMainThread))
            }
        }
    }
    try expect(delivery.0 == 4 && delivery.1,
               "background expired request is checked and delivered on main")
    // The test does not install a private Scene host; a current-but-unmounted
    // request must surface its error and release in-flight, never fake success.
    let unavailable: (NSError?, Bool) = await withCheckedContinuation { continuation in
        TPRuntimeSettingsEntry.requestPresentation(whileCurrent: { true }) { error in
            continuation.resume(returning: (error, Thread.isMainThread))
        }
    }
    try expect(unavailable.0 != nil && unavailable.1, "missing runtime host surfaces an error")
    var finalCode: Int?
    TPRuntimeSettingsEntry.requestPresentation(whileCurrent: { false }) { finalCode = $0?.code }
    try expect(finalCode == 4, "failed runtime request does not stick in-flight")
    guard checks == 17 else { throw RingOwnedChecks.Failure.assertion("Entry check count: \(checks)") }
    print("TWINPANE_ENTRY_OWNER_PASS checks=17 actualControl=true privateDirectory=false")
    return checks
}

@MainActor
private func checkCardHandles(in window: UIWindow) async throws -> Int {
    guard let parent = window.rootViewController, !window.isHidden else {
        throw RingOwnedChecks.Failure.assertion("missing visible card fixture host")
    }
    let stack = TPWindowStackController()
    parent.addChild(stack)
    stack.view.frame = parent.view.bounds
    parent.view.addSubview(stack.view)
    stack.didMove(toParent: parent)
    defer {
        stack.willMove(toParent: nil)
        stack.view.removeFromSuperview()
        stack.removeFromParent()
    }
    stack.view.layoutIfNeeded()
    return try await TPCardHandleUIKitChecks.run(in: stack)
}

@MainActor
private func checkAnimationLifecycle(in window: UIWindow) async throws -> [String: Any] {
    guard let parent = window.rootViewController, !window.isHidden else {
        throw RingOwnedChecks.Failure.assertion("missing visible animation fixture host")
    }
    let stack = TPWindowStackController()
    parent.addChild(stack)
    stack.view.frame = parent.view.bounds
    parent.view.addSubview(stack.view)
    stack.didMove(toParent: parent)
    defer {
        stack.willMove(toParent: nil)
        stack.view.removeFromSuperview()
        stack.removeFromParent()
    }
    stack.view.layoutIfNeeded()
    return try await TPAnimationUIKitChecks.run(in: stack)
}
