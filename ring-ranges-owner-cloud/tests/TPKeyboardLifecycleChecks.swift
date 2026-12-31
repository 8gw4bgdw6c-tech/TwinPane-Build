import UIKit

/// Cloud-only real Swift/UIKit calls. No system keyboard/pair or device success claim.
enum TPKeyboardLifecycleChecks {
    private enum Failure: Error { case assertion(String) }
    /// Keep the original 26 and their marker independently countable.
    static func runRoute() throws -> Int {
        precondition(Thread.isMainThread)
        var count = 0
        func check(_ value: @autoclosure () -> Bool, _ label: String) throws {
            count += 1
            if !value() { throw Failure.assertion(label) }
        }
        let owner = NSObject(), foreign = NSObject()
        // Separate from the existing twenty lifecycle assertions. These are
        // identity fixtures, not private Scene or keyboard input receipts.
        let app: [String: Any] = ["scene": owner, "token": NSObject(), "layerManager": NSObject(),
                                  "layer": NSObject(), "present": true, "paired": false]
        let external: [String: Any] = ["keyboardScene": NSObject(), "settings": NSObject(), "identifier": "keyboard"]
        func matches(_ latest: [String: Any], _ readback: [String: Any]) -> Bool {
            TPKeyboardSession.sameExternalOwner(app as NSDictionary, latest as NSDictionary,
                                               external as NSDictionary, readback as NSDictionary)
        }
        guard matches(app, external), !matches(app, [:]) else { throw Failure.assertion("external registration") }
        for key in ["scene", "token", "layerManager", "layer", "window", "present", "paired"] {
            var next = app
            if key == "present" { next[key] = false }
            else if key == "paired" { next[key] = true }
            else { next[key] = foreign }
            guard !matches(next, external) else { throw Failure.assertion("external app: " + key) }
        }
        for key in ["keyboardScene", "settings", "identifier"] {
            var next = external
            if key == "identifier" { next[key] = "changed" } else { next[key] = foreign }
            guard !matches(app, next) else { throw Failure.assertion("external keyboard: " + key) }
        }
        print("TWINPANE_EXTERNAL_OWNER_FIXTURE cases=12 realScene=false routeAuthorized=false")
        var s = TPKeyboardTransition()
        s.willShow(); s.sawExactLayer(); s.didShow()
        s.request(native: true, effective: false)
        let serial = s.serial
        try check(s.pending && !s.effectiveNative && s.phase == .visible, "saving does not switch or cancel Show")
        s.willHide(owner: owner)
        s.request(native: true, effective: false)
        try check(s.serial == serial && s.phase == .hiding, "repeat intent keeps exact WillHide")
        s.didHide(owner: foreign)
        try check(!s.didHideNotice, "wrong owner cannot retire hide")
        s.didHide(owner: owner)
        s.observeLayer(present: true)
        try check(s.didHideNotice && !s.permitsSwitch, "DidHide held while pair is still present")
        s.observeLayer(present: false)
        try check(s.permitsSwitch && s.hiddenRequest == serial && s.pending, "later verified absence joins DidHide")
        s.request(native: false, effective: false)
        try check(!s.pending && s.hiddenRequest == nil, "reversal to effective withdraws pending request")
        s.request(native: true, effective: false)
        try check(s.serial != serial && s.hiddenRequest == nil, "new request cannot use old Hide")
        s.willShow(); s.sawExactLayer(); s.willHide(owner: owner)
        s.observeLayer(present: false)
        try check(!s.permitsSwitch, "absence before DidHide never authorizes")
        s.didHide(owner: owner)
        try check(!s.permitsSwitch, "absence must be current after DidHide")
        s.observeLayer(present: false)
        try check(s.hiddenRequest == s.serial, "revalidated absence joins later DidHide")
        s.willShow(); s.sawExactLayer(); s.willHide(owner: owner)
        s.willShow(); s.sawExactLayer(); s.willHide(owner: owner)
        s.didHide(owner: owner); s.observeLayer(present: false)
        try check(!s.didHideNotice && !s.permitsSwitch, "cancelled epoch's late DidHide cannot finish successor")
        s.didHide(owner: owner); s.observeLayer(present: false)
        try check(s.permitsSwitch, "successor needs its own DidHide")
        s.observeLayer(present: true)
        try check(!s.permitsSwitch && s.pending, "layer return revokes hidden currency but not intent")
        s.willShow(); s.sawExactLayer(); s.willHide(owner: owner)
        s.request(native: false, effective: false)
        s.didHide(owner: owner); s.observeLayer(present: false)
        try check(s.permitsSwitch && s.hiddenRequest == nil && !s.pending, "withdrawal keeps natural receipt but cannot commit")
        s.willShow(); s.sawExactLayer(); s.willHide(owner: owner)
        s.request(native: false, effective: true)
        s.didHide(owner: owner); s.observeLayer(present: false)
        try check(s.effectiveNative && !s.requestedNative && s.hiddenRequest == s.serial, "reverse direction waits for its own Hide")
        s.invalidate()
        try check(s.pending && !s.permitsSwitch && s.hiddenRequest == nil, "geometry or owner loss revokes admission")
        // Same sender, geometry revoked before delivery or during the tree read.
        for before in [true, false] {
            s.willShow(); s.sawExactLayer(); s.willHide(owner: owner)
            if before { s.invalidate() }
            let old = s.takeDidHide(owner: owner)
            guard !s.didHideNotice, (old == nil) == before else { throw Failure.assertion("delivery is not proof") }
            if !before { s.invalidate() }
            s.willShow(); s.sawExactLayer(); s.willHide(owner: owner)
            s.acceptDidHide(old); s.observeLayer(present: false)
            guard !s.permitsSwitch else { throw Failure.assertion("stale delivery admitted") }
            s.didHide(owner: owner); s.observeLayer(present: false)
            guard s.hiddenRequest == s.serial else { throw Failure.assertion("delivered cancellation blocked successor") }
        }

        let a = TPNativeCanvasView(referenceSize: CGSize(width: 131, height: 250), cornerRadius: 9)
        let b = TPNativeCanvasView(referenceSize: a.bounds.size, cornerRadius: 9)
        let content = TPCardContent(UIView())
        var mounts = 0
        content.geometryDidChange = { mounts += 1 }
        content.mount(in: a, revision: 0); content.mount(in: b, revision: 0)
        content.unmount(from: a)
        try check(mounts == 2 && content.mountedCanvas === b, "same-size remount reaches owner; stale dismantle ignored")
        content.unmount(from: b)
        try check(mounts == 3 && content.mountedCanvas == nil, "unmount immediately revokes geometry")
        let original = UIView(), native = UIView(), foreignParent = UIView()
        let cycle = TPCardContent(original)
        cycle.mount(in: a, revision: 0)
        try cycle.setNativePresentation(native)
        foreignParent.addSubview(original)
        var denied = false
        do { try cycle.setNativePresentation(nil) }
        catch TPConfigurationError.invalid { denied = true }
        try check(denied && native.superview === a && original.superview === foreignParent,
                  "cannot detach current mount to restore a borrowed view")
        let newer = UIView()
        cycle.updateLayerViews([newer])
        try cycle.setNativePresentation(nil)
        try check(newer.superview === a && native.superview == nil && !cycle.usesNativePresentation,
                  "restore consumes the newest owned layer list, not the refused one")
        guard count == 20 else { throw Failure.assertion("unexpected route count \(count)") }
        print("TWINPANE_KEYBOARD_ROUTE_PASS checks=20 actualUIKit=true realPair=false realKeyboard=false")
        return count
    }

    static func run() throws -> Int {
        precondition(Thread.isMainThread)
        var count = 0
        func check(_ value: @autoclosure () -> Bool, _ label: String) throws {
            count += 1
            if !value() { throw Failure.assertion(label) }
        }
        var state = TPKeyboardTransition()
        try check(!state.permitsSwitch, "unknown is not hidden")
        state.confirmExactLayerAbsent()
        try check(!state.permitsSwitch, "absence is not DidHide")
        state.didHide()
        try check(!state.permitsSwitch, "unmatched DidHide")
        state.willShow(); state.didShow()
        try check(state.phase == .showing, "DidShow needs held exact pair")
        state.sawExactLayer(); state.didShow()
        try check(state.phase == .visible, "exact Show completion")
        state.willHide(); state.confirmExactLayerAbsent()
        try check(!state.permitsSwitch, "WillHide plus absence is insufficient")
        state.didHide()
        try check(!state.permitsSwitch, "DidHide still needs current absence")
        state.confirmExactLayerAbsent()
        try check(state.permitsSwitch, "natural Hide and absence")
        state.willShow()
        try check(!state.permitsSwitch, "reverse Show cancels hidden lease")
        state.invalidate()
        try check(!state.permitsSwitch && !state.pairedLayerSeen, "invalidation clears receipts")

        let name = "com.twinpane.cloud.keyboard." + UUID().uuidString
        guard let suite = UserDefaults(suiteName: name) else { throw Failure.assertion("suite") }
        defer { suite.removePersistentDomain(forName: name) }
        var policy = try TPKeyboardPreferences.load(from: suite)
        try check(policy.requestsNativePresentation, "defaults request native, not effective native")
        for key in ["BuiltinKeyboardMode", "ExpandFloatingWindowOnKeyboard",
                    "BuiltInPortraitExpansionEnabled", "BuiltInLandscapeExpansionEnabled"] {
            suite.set(false, forKey: key)
            policy = try TPKeyboardPreferences.load(from: suite)
            try check(policy.requestsNativePresentation, "retired key still gates the requested position")
        }
        suite.set(false, forKey: TPKeyboardPreferences.key)
        policy = try TPKeyboardPreferences.load(from: suite)
        try check(!policy.requestsNativePresentation, "select outside")
        suite.set(NSNumber(value: 1), forKey: TPKeyboardPreferences.key)
        var rejected = false
        do { _ = try TPKeyboardPreferences.load(from: suite) }
        catch TPSettingsInputError.invalid { rejected = true }
        try check(rejected, "numeric bool rejected")

        let canvas = TPNativeCanvasView(referenceSize: CGSize(width: 210, height: 377), cornerRadius: 12)
        let oldCanvas = TPNativeCanvasView(referenceSize: CGSize(width: 99, height: 211), cornerRadius: 9)
        let a = UIView(), b = UIView(), native = UIView()
        let content = TPCardContent([a])
        content.mount(in: oldCanvas, revision: content.revision)
        try content.setNativePresentation(native)
        try check(native.superview === oldCanvas && a.superview == nil, "native excludes layers")
        content.updateLayerViews([b])
        try check(b.superview == nil && native.superview === oldCanvas, "layer callback cannot overlay native")
        try content.setNativePresentation(nil)
        try check(b.superview === oldCanvas && native.superview == nil, "external restores latest exact snapshot")
        content.mount(in: canvas, revision: content.revision)
        try check(oldCanvas.contentGeometryDidChange == nil && b.superview === canvas, "old callback cleared")
        var geometryCalls = 0
        content.geometryDidChange = { geometryCalls += 1 }
        content.update(in: canvas, revision: content.revision)
        try check(geometryCalls == 1, "actual content update reaches geometry producer")
        let foreign = UIView()
        foreign.addSubview(b)
        content.retire()
        try check(b.superview === foreign, "retire does not detach successor")
        try check(canvas.contentGeometryDidChange == nil && content.geometryDidChange == nil, "retire clears callbacks")
        content.updateLayerViews([a])
        content.mount(in: canvas, revision: content.revision)
        try check(a.superview == nil && !content.owns(a), "late update cannot revive retired content")
        rejected = false
        do { try content.setNativePresentation(native) }
        catch TPConfigurationError.invalid { rejected = true }
        try check(rejected, "retired native admission rejected")
        guard count == 26 else { throw Failure.assertion("unexpected count \(count)") }
        print("TWINPANE_KEYBOARD_LIFECYCLE_PASS checks=26 actualUIKit=true realPair=false realKeyboard=false")
        return count
    }
}
