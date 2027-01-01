import UIKit
import SwiftUI

// Real router, ranges, selection and launch guard. Only system samples, catalog
// and the final dispatch are fixtures. No synthetic UITouch or launch request.
@MainActor enum TPGesturePortChecks {
    private enum Failure: Error { case reject(String) }
    private final class Pan: UIPanGestureRecognizer {
        var point = CGPoint.zero
        var travel = CGPoint.zero
        override func location(in view: UIView?) -> CGPoint { point }
        override func translation(in view: UIView?) -> CGPoint { travel }
        override func velocity(in view: UIView?) -> CGPoint { .zero }
    }

    static func run() throws -> Int {
        var count = 0
        func check(_ ok: Bool, _ name: String) throws {
            guard ok else { throw Failure.reject(name) }
            count += 1
        }
        var prefs = try TPWindowPreferences(customRatioEnabled: true, ratioWeight: 17,
            customDampingEnabled: false, damping: 1.1, fourEdges: true, floatingAdmissionEnabled: true)
        prefs.shortcutApplicationIDs = ["fixture"]
        let store = try TPSettingsStore(preferences: prefs, applications: [], headerApplicationIDs: [])
        let stack = TPWindowStackController()
        stack.loadViewIfNeeded()
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 800)
        stack.view.frame = bounds
        let owner = try TPRingSelectionOwner.initial(settings: store, stack: stack, minimum: 400, maximum: 800)
        let device = UIView(frame: bounds), pan = Pan(target: nil, action: nil)
        let contact = NSObject(), second = NSObject()
        defer { withExtendedLifetime((contact, second, device)) {} }
        device.addGestureRecognizer(pan)
        var launches = 0, reads = 0
        let input = TPSystemRingInput(owner: owner, stack: stack, catalog: {
            reads += 1
            return [["bundleIdentifier":"fixture", "displayName":"Fixture", "isSystem":false,
                     "image":UIImage(), "launchOrientation":3]]
        }, launchShortcut: { _, id, direction, origin, valid in
            try check(valid() && id == "fixture" && direction == 3 &&
                      origin == CGPoint(x: pan.point.x / 400, y: pan.point.y / 800), "wrong target")
            launches += 1
        })
        let left = CGPoint(x: 15, y: 730), right = CGPoint(x: 385, y: 680)
        func down(_ start: CGPoint) throws {
            pan.point = start; pan.travel = .zero
            try input.receiveHandle(.down, recognizer: pan, touch: contact, state: .possible, start: start)
        }
        func send(_ event: TPSystemRingInput.Event, _ state: UIGestureRecognizer.State) throws {
            try input.receiveHandle(event, recognizer: pan, touch: contact, state: state)
        }
        func select(_ start: CGPoint) throws {
            try down(start)
            let isRight = start == right
            try check(input.trackingHandle && owner.ownsLiveSequence(pan) && owner.fingerStartLocation == start && owner.edge == isRight, "lost down")
            try input.receive(.reset, recognizer: pan, touch: nil, state: .possible, participantActive: false)
            try send(.move, .began)
            try check(owner.translationPadding == .zero && owner.scale == 0, "began advanced")
            pan.travel.x = isRight ? -12 : 12
            try send(.move, .changed)
            try check(owner.translationPadding.width == pan.travel.x && owner.scale == 0, "padding")
            pan.point = CGPoint(x: isRight ? 300 : 100, y: 660)
            pan.travel = CGPoint(x: pan.point.x-start.x, y: pan.point.y-start.y)
            try send(.move, .changed)
            try check(owner.scale == 1 && !owner.pinned, "expand")
            try send(.move, .changed)
            try check(owner.hasPinnedSelection && owner.selectedIndex == 999, "pin")
            pan.point.x += isRight ? 40 : -40
            try send(.move, .changed)
            try check(owner.selectedIndex == 0, "missing shortcut")
        }
        try down(CGPoint(x:200,y:400))
        store.isModifyingRing = true
        try down(left)
        store.isModifyingRing = false
        try check(!input.trackingHandle && reads == 0, "outside or editor accepted")
        for start in [left,right] {
            try select(start)
            try send(.up,.ended); try send(.up,.ended)
            try check(!input.trackingHandle && !owner.ownsLiveSequence(pan) && owner.scale == 0 && owner.selectedIndex == 999, "not retired")
        }
        try check(launches == 2 && reads == 1, "launch count or catalog cache")
        try select(left); try send(.cancel,.cancelled); try send(.up,.ended)
        try select(right); try input.receiveHandle(.up, recognizer: pan, touch: second, state: .ended)
        try select(left); input.interrupt(); try send(.up,.ended)
        try select(right); try store.apply(.setOption(id: "triggerEdge", value: .choice("1"))); try send(.up,.ended)
        try down(right)
        try check(!input.trackingHandle && launches == 2 && owner.scale == 0, "cancel, replacement or disabled edge launched")
        try down(left); try send(.up,.failed)
        try check(!input.trackingHandle && launches == 2, "failed Pan leaked")
        for dir in [1,3,4] {
            owner.presentation.orientationRawValue = dir
            let zone = input.handleRects[0]
            try down(CGPoint(x:zone.midX,y:zone.midY))
            try check(!owner.edge && input.trackingHandle, "wrong orientation")
            try send(.reset,.possible)
        }
        input.retire(); try down(left)
        try check(!input.trackingHandle && owner.isRetiredFromHost && launches == 2, "stale host")

        let slots: [TPRingItem] = [
            .window(TPRingWindowItem(id: UUID(), bundleID: "blank", title: nil, image: nil)),
            .window(TPRingWindowItem(id: UUID(), bundleID: "visible", title: nil, image: UIImage())),
            .systemShortcut(.record, UIImage()), .shortcut("fixture", UIImage(), orientation: 1)
        ]
        try check(!TPSystemRingInput.selectsItem(slots, pinned: true, index: 0), "blank window swallowed flick")
        try check(TPSystemRingInput.selectsItem(slots, pinned: true, index: 1), "window lost priority")
        try check(TPSystemRingInput.selectsItem(slots, pinned: true, index: 2), "record fell through to flick")
        try check(TPSystemRingInput.selectsItem(slots, pinned: true, index: 3), "app fell through to flick")
        try check(!TPSystemRingInput.selectsItem(slots, pinned: false, index: 2), "unpinned tool claimed release")
        try check(!TPSystemRingInput.selectsItem(slots, pinned: true, index: 999), "sentinel claimed release")
        // Delivered A43 and Run139 releases; neither predicted enough travel to act.
        for dy in [-198.4043370664856, -37.97906616951053, -200.0, 200.0] {
            try check(TPGestureContract.homeSwipe(location: .zero, predictedEnd: CGPoint(x: 0, y: dy)) == nil,
                      "non-flick took Home action")
        }
        try check(TPGestureContract.shouldCommitHomeClose(location: .zero, predictedEnd: CGPoint(x: 0, y: -201)) &&
                  TPGestureContract.shouldCommitHomeFullscreen(location: .zero, predictedEnd: CGPoint(x: 0, y: 201)),
                  "valid Home flick rejected")

        let values = try TPRuntimeLaunchConfiguration.make(preferences:prefs,orientation:1,
            screenBounds:bounds,canvasBounds:bounds)
        let config = try TPWindowConfiguration(values)
        let geometry = try TPSceneGeometry(values["sceneGeometry"] as! NSDictionary, referenceSize:config.referenceSize)
        for scale in [0.8, 1.0, 1.25] {
            let model = try TPWindowModel(configuration:config, sceneGeometry:geometry)
            var state = geometry.displayState!
            state.scales[0] = scale
            state.offsets[0].y = -21
            try model.updateSceneDisplayState(state)
            let frame = model.frame, t = Date(timeIntervalSince1970: 200)
            let p = CGPoint(x:100, y:frame.maxY + 2)
            let drag = model.receiveGesture(origin:p,time:t,epoch:0,active:nil,startFrame:frame,classify:{TPGestureEdge})!
            try check(model.freezeGesture(drag),"freeze")
            model.sampleSceneDrag(drag,location:p,translation:.zero,time:t)
            model.sampleSceneDrag(drag,location:p,translation:CGSize(width:2,height:1),time:t.addingTimeInterval(0.01))
            let vector = CGSize(width:23,height:18)
            let target = frame.offsetBy(dx:scale >= 1 ? 0 : 21,dy:17)
            try check(model.dragFrame(drag,translation:vector) == target && model.finishDrag(drag,by:vector) && model.frame == target, "wide move")
            model.gestureCapture = nil
            for (j,x) in [105,105,300].enumerated() {
                let now = t.addingTimeInterval(Double(j+1))
                let pos = CGPoint(x:CGFloat(x), y:model.frame.maxY+2)
                let c = model.receiveGesture(origin:pos,time:now,epoch:0,active:nil,startFrame:model.frame,classify:{TPGestureEdge})!
                var tap = TPHomeTapSequence()
                tap.record(origin:pos,time:now,translation:.zero,startFrame:model.frame,epoch:0,region:TPGestureEdge,longPress:false)
                try check(model.observeHomeTap(tap) && model.freezeGesture(c) && model.finishDrag(c,by:.zero), "edge tap")
                model.gestureCapture = nil
                try check(!model.consumeHomeTap(tap,origin:pos,time:now,translation:.zero,count:2,epoch:0,expectedRegion:TPGestureEdge),"double tap claimed default single")
                try check(model.consumeHomeTap(tap,origin:pos,time:now,translation:.zero,count:1,epoch:0,expectedRegion:TPGestureEdge),"tap owner")
                try model.toggleWideEdge(tap.capture!,tapX:pos.x)
                let expected = scale > 1 ? [CGFloat(250),200,150][j] : target.midX
                try check(model.frame.midX == expected && model.frame.midY == target.midY && model.frame.size == target.size,"current offset only")
            }
        }
        return count
    }

    // Call from the simulator harness after a real production host has joined a
    // foreground Scene. Do not use this as evidence of physical touch delivery.
    static func checkMounted(in window: UIWindow, editing: Bool) throws {
        guard let stack = window.rootViewController as? TPWindowStackController,
              let ring = stack.children.compactMap({ $0 as? TPRuntimeRingController }).first,
              let root = ring.view as? TPRuntimeRingRootView, let view = root.edgeHandles,
              view.window === window, view.input === ring.systemInput,
              view.bounds == TwinPaneRingDisplayMetrics.materialFrame,
              let pans = view.gestureRecognizers, pans.count == 1,
              (pans[0] as? UIPanGestureRecognizer)?.maximumNumberOfTouches == 1 else {
            throw Failure.reject("mounted gesture owner")
        }
        for box in view.input.handleRects {
            let point = CGPoint(x:box.midX,y:box.midY)
            let hit = window.hitTest(view.convert(point,to:window), with:nil)
            guard (hit === view) == !editing else { throw Failure.reject("wrong edge hit while editing=\(editing)") }
        }
        guard !view.point(inside:CGPoint(x:view.bounds.midX,y:view.bounds.midY),with:nil) else {
            throw Failure.reject("center intercepted")
        }
    }
}
