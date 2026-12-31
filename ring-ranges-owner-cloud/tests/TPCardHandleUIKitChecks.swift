import UIKit
import SwiftUI

/// Compile into the iOS test host with TwinPane sources. Use an empty, attached
/// stack on the main thread, not the live overlay. No synthetic UITouch events.
@MainActor enum TPCardHandleUIKitChecks {
    enum Failure: Error { case assertion(String) }
    #if TP_RING_STATE_CHECKS && TP_NATIVE_FIRST_MOUNT_TEST
    private static func firstMount(_ config: NSDictionary, in stack: TPWindowStackController,
                                   window: UIWindow) async throws {
        let app = TPSettingsApplication(image: nil, title: "test", bundleID: "demo.first",
            isSystem: false, isCustom: false, isEnabled: false, connection: .connected)
        let cases = [("external", 0), ("inactive", 0), ("present", 1), ("unclear", 2),
                     ("manager", 3), ("token", 3), ("owner", 3), ("window", 3),
                     ("newLayer", 3), ("invalidated", 3), ("exact", 3)]
        for (key, expectedReads) in cases {
            let scene = TPActionSceneFixture()
            scene.isValid = true; scene.isActive = key != "inactive"
            scene.listed = true; scene.hosting = true
            try stack.beginSceneMount(scene)
            defer { stack.finishSceneMount(scene) }
            let host = try scene.makeTestHost()
            let card = try TPCardViewController(checkingApplication: app, configuration: config,
                asIcon: false, checkingHost: host)
            card.checkActivity(.launching(UUID()))
            let standby = UIView(), container = UIView()
            host.view.addSubview(container)
            let token = NSObject(), manager = NSObject(), owner = NSObject(), presenter = NSObject()
            var reads = 0, honest = true
            do {
                let receipt = try await card.checkFirstAppMount(scene, stack: stack, window: window,
                    native: key != "external", standby: standby) { session in
                    reads += 1
                    let state = session.snapshot
                    honest = honest && state["selectedNative"] as? Bool == (reads > 1) &&
                        state["verifiedAppMount"] as? Bool == false && state["effectiveNative"] as? Bool == false &&
                        state["routeAuthorized"] as? Bool == false && state["naturalHidden"] as? Bool == false
                    var raw: [String: Any] = ["scene": scene, "token": token, "layerManager": manager,
                        "present": key == "present", "paired": false, "routeAuthorized": false]
                    if reads > 1 {
                        raw["window"] = window; raw["appView"] = host.view; raw["appOwner"] = owner
                        raw["container"] = container; raw["appPresenter"] = presenter
                        raw["hostsClear"] = key != "unclear"
                    }
                    if reads == 3 {
                        switch key {
                        case "manager": raw["layerManager"] = NSObject()
                        case "token": raw["token"] = NSObject()
                        case "owner": raw["appOwner"] = NSObject()
                        case "window": raw["window"] = UIWindow(frame: window.frame)
                        case "newLayer": raw["present"] = true
                        case "invalidated": session.invalidate("fixture")
                        default: break
                        }
                    }
                    return raw as NSDictionary
                }
                let state = receipt.snapshot
                guard key == "exact", host.view.window === window, standby.superview == nil,
                      state["verifiedAppMount"] as? Bool == true, state["effectiveNative"] as? Bool == false,
                      state["routeAuthorized"] as? Bool == false, state["naturalHidden"] as? Bool == false,
                      state["pending"] as? Bool == true,
                      let mounted = card.keyboardLifecycleSnapshot(),
                      mounted["verifiedAppMount"] as? Bool == true,
                      mounted["effectiveNative"] as? Bool == false,
                      mounted["routeAuthorized"] as? Bool == false else {
                    throw Failure.assertion("false receipt or card-session binding: " + key)
                }
                do {
                    try await receipt.checkFirstMount(of: scene, in: window) { throw Failure.assertion("replayed") }
                    throw Failure.assertion("duplicate accepted")
                } catch TPConfigurationError.invalid(let reason) where reason == "native App first mount already consumed" { }
                receipt.invalidate("fixture")
                guard receipt.snapshot["verifiedAppMount"] as? Bool == false else { throw Failure.assertion("stale") }
                try stack.removeCard(card)
                guard receipt.snapshot["retired"] as? Bool == true,
                      card.keyboardLifecycleSnapshot() == nil else {
                    throw Failure.assertion("retired card kept keyboard session")
                }
            } catch TPConfigurationError.invalid(let why) where why == "native App first mount rejected" && key != "exact" { }
            print("TWINPANE_FIRST_CASE \(key) reads=\(reads)/\(expectedReads) honest=\(honest) closed=\(host.isClosed) retired=\(card.isRetired) detached=\(card.parent == nil) empty=\(!stack.hasCardChildren) released=\(host.view.superview == nil)")
            guard reads == expectedReads, honest, host.isClosed, card.isRetired,
                  card.parent == nil, !stack.hasCardChildren, host.view.superview == nil else {
                throw Failure.assertion("first mount: " + key)
            }
        }
        print("TWINPANE_NATIVE_FIRST_FIXTURE cases=\(cases.count) realScene=false routeAuthorized=false")
    }
    #endif

    static func run(in stack: TPWindowStackController) async throws -> Int {
        var modes = 0
        guard let canvas = stack.viewIfLoaded as? TPWindowStackView,
              let window = canvas.window, !stack.hasCardChildren else {
            throw Failure.assertion("requires a mounted empty test stack")
        }
        let screen = window.screen.bounds
        let band = 0.04 * max(screen.width, screen.height)
        func check(_ ok: Bool, _ note: String) throws {
            if !ok { throw Failure.assertion(note) }
        }
        let cold = TPCardContent([])
        let scratch = TPNativeCanvasView(referenceSize: screen.size, cornerRadius: 12)
        let entrance = TPCardViewController.entrySurface(frame: scratch.bounds, radius: 12, icon: nil)
        cold.entry = entrance
        cold.mount(in: scratch, revision: cold.revision)
        try check(entrance.superview === scratch && !entrance.isUserInteractionEnabled &&
                  !cold.owns(entrance) && !cold.isMounted(in: scratch), "Entry counted as app content")
        let live = UIView()
        cold.replace(with: [live])
        try check(entrance.superview == nil && cold.entry == nil && live.superview === scratch &&
                  cold.isMounted(in: scratch), "Content did not replace entrance")
        cold.replace(with: [])
        try check(scratch.subviews.isEmpty, "A later empty snapshot replayed first launch")
        cold.retire()
        for four in [false, true] {
            let prefs = try TPWindowPreferences(customRatioEnabled: false, ratioWeight: 17,
                customDampingEnabled: false, damping: 1.1, fourEdges: four)
            let config = try TPRuntimeLaunchConfiguration.make(preferences: prefs, orientation: 1,
                screenBounds: screen, canvasBounds: canvas.bounds)
            let values = try TPWindowConfiguration(config)
            #if TP_RING_STATE_CHECKS && TP_NATIVE_FIRST_MOUNT_TEST
            if !four { try await firstMount(config, in: stack, window: window) }
            #endif
            try check(abs(values.gestureWidth - band) < 0.001, "wrong launch width")
            let button = UIButton(type: .system)
            button.setTitle("native", for: .normal)
            let card = try TPCardViewController(contentView: button, configuration: config)
            try stack.addCard(card)
            canvas.layoutIfNeeded()
            card.view.layoutIfNeeded()
            guard let root = card.view as? TPCardRootView,
                  let host = card.children.first as? UIHostingController<TPCardRenderer> else {
                throw Failure.assertion("missing real card host")
            }
            host.view.layoutIfNeeded()
            for _ in 0..<20 {
                if button.window === window, root.hitRegion?.window === window { break }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            guard button.window === window, let region = root.hitRegion, region.window === window, region.isDescendant(of: host.view),
                  let wrapper = button.superview as? TPNativeCanvasView else {
                throw Failure.assertion("render pass did not mount hit region and native content")
            }
            let f = values.initialFrame
            func hit(_ p: CGPoint) -> UIView? { canvas.hitTest(p, with: nil) }
            func trace(_ p: CGPoint, actual: UIView?) {
                func label(_ v: UIView?) -> String {
                    guard let v else { return "nil" }
                    return "\(String(reflecting: type(of: v))):\(ObjectIdentifier(v))"
                }
                let local = wrapper.convert(p, from: canvas)
                let registered = region.convert(p, from: canvas)
                let direct = wrapper.hitTest(local, with: nil)
                var ancestry = [String]()
                var cursor = actual
                while let view = cursor, ancestry.count < 10 {
                    ancestry.append(label(view))
                    cursor = view.superview
                }
                print("TWINPANE_HIT_FAILURE four=\(four) point=\(p) wanted=\(label(button)) actual=\(label(actual)) ancestors=\(ancestry)")
                print("TWINPANE_HIT_FRAME window=\(label(windowHit(p))) root=\(root.point(inside: root.convert(p, from: canvas), with: nil)) region=\(region.contains(registered)) native=\(label(direct)) expectedFrame=\(f) buttonFrame=\(button.convert(button.bounds, to: canvas)) local=\(local) registered=\(registered)")
                func inspect(_ view: UIView) {
                    if let leaf = view as? TPCardEdgeSurface.Surface {
                        let point = leaf.convert(p, from: canvas)
                        print("TWINPANE_HIT_EDGE target=\(label(leaf)) local=\(point) bounds=\(leaf.bounds) inside=\(leaf.point(inside: point, with: nil)) enabled=\(leaf.isUserInteractionEnabled)")
                    }
                    for child in view.subviews { inspect(child) }
                }
                inspect(host.view)
            }
            func expectButton(_ p: CGPoint, _ message: String) throws {
                let actual = hit(p)
                guard actual === button else {
                    trace(p, actual: actual)
                    throw Failure.assertion(message)
                }
            }
            func windowHit(_ p: CGPoint) -> UIView? {
                window.hitTest(window.convert(p, from: canvas), with: nil)
            }
            // A hit on the hosting root alone passed the old check. Require
            // the same concrete leaf from both the window and the stack.
            var surface: TPCardEdgeSurface.Surface?
            func edge(_ p: CGPoint) throws {
                let actual = hit(p)
                guard let v = actual as? TPCardEdgeSurface.Surface,
                      v.isDescendant(of: host.view), !v.isDescendant(of: wrapper),
                      v.window === window, windowHit(p) === v,
                      surface == nil || surface === v else {
                    trace(p, actual: actual)
                    throw Failure.assertion("edge missed its UIKit leaf at \(p); actual \(String(describing: actual))")
                }
                surface = v
            }
            try expectButton(CGPoint(x:f.midX, y:f.midY), "native center stolen")
            try expectButton(CGPoint(x:f.minX+1, y:f.midY), "native side stolen")
            let gap = band > 16 ? (16 + band) / 2 : band / 2
            try edge(CGPoint(x:f.midX, y:f.minY-gap))
            try edge(CGPoint(x:f.midX-f.width/4, y:f.maxY+gap))
            try edge(CGPoint(x:f.midX, y:f.maxY+gap))
            try edge(CGPoint(x:f.maxX, y:f.maxY+band/4))
            try edge(CGPoint(x:f.maxX, y:f.minY-band/4))
            // The rounded cutouts lie inside the native representable's layout
            // rectangle. Outer-gap samples alone never exercised this overlap.
            let radius = values.cornerRadius * f.width / values.referenceSize.width
            let inset = radius * 0.15
            let cutouts = [
                CGPoint(x:f.minX+inset, y:f.minY+inset),
                CGPoint(x:f.maxX-inset, y:f.minY+inset),
                CGPoint(x:f.maxX-inset, y:f.maxY-inset),
                CGPoint(x:f.minX+inset, y:f.maxY-inset)
            ]
            let contentPath = UIBezierPath(roundedRect:f, cornerRadius:radius)
            for point in cutouts {
                try check(f.contains(point) && !contentPath.contains(point), "cutout fixture is not outside rounded content")
                try edge(point)
            }
            try check(hit(CGPoint(x:f.midX, y:f.midY)) === button, "front edge ring stole native center")
            try check(hit(CGPoint(x:f.minX+1, y:f.midY)) === button, "front edge ring stole native side")
            print("TWINPANE_CARD_ROUNDED_CUTOUT_PASS corners=4 fourEdges=\(four) nativePreserved=true systemTouch=false")
            let side = CGPoint(x:f.minX-gap, y:f.midY)
            if four { try edge(side) } else { try check(hit(side) == nil, "side indent blocked") }
            try check(hit(CGPoint(x:f.midX, y:f.minY-band-1)) == nil, "outside blocked")
            try check(hit(CGPoint(x:f.minX-band+1, y:f.minY-band+1)) == nil, "rounded cutout blocked")
            guard let leaf = surface else { throw Failure.assertion("missing edge surface") }
            try check(root.hitRegion === leaf, "stale edge registration")
            for x in [f.minX - 5, f.maxX + 5] {
                for y in [f.minY - 5, f.maxY + 5] { try edge(CGPoint(x: x, y: y)) }
            }
            let overlay = UIButton(frame: CGRect(x: 0, y: 0, width: 12, height: 12))
            overlay.center = root.convert(cutouts[0], from: canvas)
            root.addSubview(overlay)
            let keptOverlay = hit(cutouts[0]) === overlay && windowHit(cutouts[0]) === overlay
            overlay.removeFromSuperview()
            try check(keptOverlay, "cutout stole a foreground control")
            leaf.isUserInteractionEnabled = false
            let disabled = hit(cutouts[0]) !== leaf && windowHit(cutouts[0]) !== leaf
            leaf.isUserInteractionEnabled = true
            try check(disabled, "disabled edge received a cutout")
            try edge(cutouts[0])
            print("TWINPANE_EDGE_OWNER_PASS four=\(four) outside=4 overlay=true disabled=true")
            for p in [CGPoint(x:f.midX, y:f.midY), CGPoint(x:f.minX+1, y:f.midY),
                      CGPoint(x:f.maxX-1, y:f.midY), CGPoint(x:f.midX, y:f.minY+1)] {
                try check(!leaf.point(inside:leaf.convert(p, from:canvas), with:nil) &&
                          windowHit(p) === button, "content hole swallowed a native touch")
            }
            try check(leaf.point(inside:leaf.convert(side, from:canvas), with:nil) == four,
                      "UIKit bypassed the side indent")
            let outside = CGPoint(x:f.minX-band+1, y:f.minY-band+1)
            try check(!leaf.point(inside:leaf.convert(outside, from:canvas), with:nil),
                      "UIKit used a rectangular outer hit")
            card.withdrawFloating()
            try check(hit(CGPoint(x:f.midX, y:f.minY-gap)) == nil, "withdrawn card intercepted edge")
            try stack.removeCard(card)
            #if TP_RING_STATE_CHECKS
            // Synchronous receiver substitute; the real bridge and stack decide retention.
            let id = "demo.fullscreen"
            let app = TPSettingsApplication(image:nil, title:id, bundleID:id, isSystem:false,
                isCustom:false, isEnabled:false, connection:.connected)
            func mount(_ scene: TPActionSceneFixture) throws -> TPCardViewController {
                scene.clientBundle=id
                scene.isValid=true
                scene.isActive=true
                scene.contentState=2
                scene.listed=true
                scene.hosting=true
                let native=try scene.makeTestHost()
                let owner=try TPCardViewController(checkingApplication:app, configuration:config,
                    asIcon:false, checkingHost:native)
                try stack.addCard(owner)
                owner.checkActivity(.running)
                return owner
            }
            let peer=TPActionSceneFixture(), target=TPActionSceneFixture()
            let sibling=try mount(peer), active=try mount(target)
            let oldRoot=active.viewIfLoaded
            if four {
                let store = try TPSettingsStore(preferences: prefs, applications: [], headerApplicationIDs: [])
                stack.bindFloatingAdmissionPolicy(store)
                defer { stack.unbindFloatingAdmissionPolicy() }
                for owner in [sibling, active] {
                    owner.observeDamping(from: store)
                    owner.view.layoutIfNeeded()
                }
                for _ in 0..<20 {
                    if sibling.canRecallFromHandle(settings: store) && active.canRecallFromHandle(settings: store) { break }
                    try await Task.sleep(nanoseconds: 50_000_000)
                }
                try check(sibling.canRecallFromHandle(settings: store) && active.canRecallFromHandle(settings: store),
                          "two mounted Scene cards required")
                stack.observeCurrentApplicationBundleIdentifier(id)
                try check(!stack.withdrawForHandle(active, settings: store, whileCurrent: { true }), "foreground withdrawal")
                stack.clearCurrentApplicationBundleIdentifier()
                active.checkActivity(.launching(UUID()))
                try check(!stack.withdrawForHandle(active, settings: store, whileCurrent: { true }) && !active.isRetired,
                          "pending Scene withdrawal")
                active.checkActivity(.running)
                try check(stack.withdrawForHandle(active, settings: store, whileCurrent: { true }) &&
                          active.floatingWithdrawn && !sibling.floatingWithdrawn, "target withdrawal")
                try stack.toggleFromHandle(settings: store) { true }
                try check(active.floatingWithdrawn && sibling.floatingWithdrawn, "peer withdrawal")
                stack.observeCurrentApplicationBundleIdentifier(id)
                try stack.toggleFromHandle(settings: store) { true }
                try check(active.floatingWithdrawn && sibling.floatingWithdrawn, "foreground recall")
                stack.clearCurrentApplicationBundleIdentifier()
                try stack.toggleFromHandle(settings: store) { true }
                try check(!active.floatingWithdrawn && !sibling.floatingWithdrawn && active.viewIfLoaded === oldRoot &&
                          active.holdsScene(target) && sibling.holdsScene(peer) && stack.currentCardID == active.floatingID &&
                          stack.floatingCards.isEmpty, "lost, replaced, reordered or promoted a first-open Scene")
                print("TWINPANE_HANDLE_GROUP_PASS sameBundle=true count=2 systemTouch=false realScene=false")
            }
            var refused=false
            do { _ = try active.checkHomeFullscreen() } catch { refused=true }
            try check(refused && target.fullscreenRequests == 1 && active.holdsScene(target) &&
                active.parent === stack && oldRoot?.superview === canvas, "denied fullscreen lost owner")
            target.acceptsFullscreen=true
            target.duringFullscreen = { [weak active] in active?.cancelCurrentGesture() }
            var stale=false
            do { _ = try active.checkHomeFullscreen() } catch { stale=true }
            try check(stale && target.fullscreenRequests == 2 && active.holdsScene(target) &&
                active.parent === stack && oldRoot?.superview === canvas, "stale request consumed owner")
            target.duringFullscreen=nil
            try check(try active.checkHomeFullscreen(), "positive synchronous receipt rejected")
            try check(target.fullscreenRequests == 3 && active.isRetired && !active.holdsScene(target) &&
                oldRoot?.superview == nil && active.parent == nil && peer.fullscreenRequests == 0 &&
                sibling.holdsScene(peer) && sibling.parent === stack && stack.ringWindowSnapshot().count == 1,
                "fullscreen retained visual or removed same-bundle peer")
            try stack.removeCard(sibling)
            #endif
            modes += 1
        }
        return modes
    }
}
