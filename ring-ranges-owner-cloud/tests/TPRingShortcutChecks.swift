import UIKit

// Add to the -D TP_RING_STATE_CHECKS target and call try TPRingShortcutChecks.run().
// Only the catalog and launch boundary are substitutes; no system launch or private hook.
@MainActor
private final class TPShortcutPan: UIPanGestureRecognizer {
    var sample = CGPoint.zero
    var movement = CGPoint.zero
    override func translation(in view: UIView?) -> CGPoint { movement }
    override func velocity(in view: UIView?) -> CGPoint { .zero }
    override func location(in view: UIView?) -> CGPoint { sample }
}

@MainActor
enum TPRingShortcutChecks {
    private enum Failure: Error { case assertion(String), denied }

    static func run() throws {
        func check(_ value: Bool, _ message: String) throws {
            if !value { throw Failure.assertion(message) }
        }
        var preferences = try TPWindowPreferences(customRatioEnabled: false, ratioWeight: 18,
            customDampingEnabled: false, damping: 1.1, fourEdges: false, floatingAdmissionEnabled: true)
        preferences.shortcutApplicationIDs = ["b", "lost", "a", "no.icon", "c", "d", "e"]
        let decoded = try JSONDecoder().decode(TPWindowPreferences.self, from: JSONEncoder().encode(preferences))
        let store = try TPSettingsStore(preferences: decoded, applications: [], headerApplicationIDs: [])
        let stack = TPWindowStackController()
        stack.loadViewIfNeeded()
        let device = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        stack.view.frame = device.bounds
        stack.bindFloatingAdmissionPolicy(store)
        let pan = TPShortcutPan(target: nil, action: nil)
        device.addGestureRecognizer(pan)
        let touch = NSObject()
        defer { withExtendedLifetime((device, touch)) {} }
        let selection = try TPRingSelectionOwner.initial(settings: store, stack: stack, minimum: 400, maximum: 800)
        let ring = selection.ring
        let icon = UIImage()
        let records: [[String: Any]] = ["a", "b", "c", "d", "e", "no.icon", "unused"].map { id in
            var record: [String: Any] = ["bundleIdentifier": id, "displayName": id,
                "isSystem": false, "launchOrientation": id == "b" ? 3 : 1]
            if id != "no.icon" { record["image"] = id == "b" ? icon : UIImage() }
            return record
        }
        var reads = 0
        var launched: [String] = []
        var deny = false
        var invalidate: (() -> Void)?
        let input = TPSystemRingInput(owner: selection, stack: stack, catalog: {
            reads += 1
            return records
        }, launchShortcut: { _, id, orientation, _, valid in
            invalidate?()
            guard valid() else { return }
            if deny { throw Failure.denied }
            launched.append("\(id):\(orientation)")
        })
        func send(_ event: TPSystemRingInput.Event, _ state: UIGestureRecognizer.State,
                  _ point: CGPoint? = nil) throws {
            try input.receive(event, recognizer: pan, touch: touch, state: state,
                              participantActive: true, hitPoint: point)
        }
        func pin(_ slot: Int?, left: Bool = false) throws {
            let edge = left ? CGPoint(x: 15, y: 730) : CGPoint(x: 385, y: 680)
            let center = CGPoint(x: left ? 100 : 300, y: 660)
            pan.movement = CGPoint(x: left ? 150 : -150, y: 0)
            pan.sample = edge
            try send(.hit, .possible, edge)
            try send(.admit, .possible)
            try send(.down, .possible)
            pan.sample = center
            try send(.move, .began)
            for _ in 0..<3 { try send(.move, .changed) }
            try check(selection.hasPinnedSelection && selection.edge == !left, "Missing edge pin")
            if let slot {
                let layout = TwinPaneRingItemLayout(radius: ring.radius, iconWidth: ring.iconWidth,
                    localSweepDegrees: ring.tailDegree, distributedSweepDegrees: ring.tailDegree)
                let point = layout.polar(itemIndex: slot, groups: ring.ranges)
                let dx = CGFloat(point.radius * cos(point.radians))
                let dy = CGFloat(point.radius * sin(point.radians))
                pan.sample = CGPoint(x: center.x + (left ? -dx : dx), y: center.y + dy)
                try send(.move, .changed)
                try check(selection.selectedIndex == slot, "Wrong slot \(slot): \(selection.selectedIndex)")
            }
        }
        func release() throws {
            try send(.up, .ended)
            try check(!selection.ownsLiveSequence(pan) && ring.selectedIndex == 999 && selection.scale == 0,
                      "Release retained the ring")
        }
        try send(.hit, .possible, CGPoint(x: 15, y: 730))
        try send(.hit, .possible, CGPoint(x: 385, y: 680))
        try check(reads == 0 && store.snapshot.applications.isEmpty, "A hit enumerated the catalog")
        try pin(0)
        let expected: [TPRingItem.ID] = [.shortcut("b"), .shortcut("a"), .shortcut("c"), .shortcut("d"), .shortcut("e")]
        let items = ring.items(in: stack)
        try check(items.map(\.id) == expected && items.first?.image === icon && selection.managerCount == 5 &&
                  ring.ranges.count == 2 && stack.ringWindowSnapshot().isEmpty, "Cold projection or identity")
        let iconValues = ring.iconParameters(for: items[0].windowItem, index: 0, polarRadians: 0,
            polarRadius: ring.radius, capture: ring.captureIcons(), firstRotationRadians: 0,
            counterRotationRadians: 0, mirrorX: 1, mirrorY: 1)
        try check(!iconValues.matchesMovedWindow && iconValues.projection.zIndex == 1, "Shortcut hidden or unselected")
        try release()
        try send(.up, .ended)
        try pin(1, left: true); try release()
        try pin(4); try release()
        let good = ["b:3", "a:1", "e:1"]
        try check(launched == good && reads == 1 && !stack.hasCardChildren, "Wrong release, repeated read or fake card")

        try pin(nil); try release()
        try pin(0); ring.selectedIndex = 5; try release()
        try pin(0); ring.selectedIndex = -1; try release()
        try pin(0); pan.sample.x = -1; try release()
        try pin(0); pan.sample.y = device.bounds.maxY; try release()
        try pin(0); try send(.cancel, .cancelled); try release()
        try pin(0); try send(.reset, .possible); try release()
        try pin(0); stack.observeCurrentApplicationBundleIdentifier("front"); try release()
        stack.observeCurrentApplicationBundleIdentifier("b")
        try pin(0); try release()
        stack.observeCurrentApplicationBundleIdentifier("front")
        try pin(0); invalidate = { input.interrupt() }; try release(); invalidate = nil
        try pin(0)
        try store.apply(.setApplicationShortcut(bundleID: "b", enabled: false))
        try store.apply(.setApplicationShortcut(bundleID: "b", enabled: true))
        try release()
        try store.apply(.setFilter("does-not-match"))
        try check(launched == good && ring.items(in: stack).map(\.id) == Array(expected.dropFirst()) + [.shortcut("b")],
                  "Cancelled, stale, unselected, or search-filtered shortcut dispatched")
        try pin(0)
        deny = true
        do {
            try release()
            throw Failure.assertion("Launch failure swallowed")
        } catch Failure.denied {}
        deny = false
        try check(!selection.ownsLiveSequence(pan) && ring.selectedIndex == 999 && selection.scale == 0 &&
                  launched == good, "Rejected launch did not tear down cleanly")

        let config = try TPRuntimeLaunchConfiguration.make(preferences: store.preferences.forLaunch(of: "a"),
            orientation: 1, screenBounds: device.bounds, canvasBounds: device.bounds)
        let app = TPSettingsApplication(image: nil, title: "A", bundleID: "a", isSystem: false,
            isCustom: false, isEnabled: false, connection: .connected)
        let first = try TPCardViewController(checkingApplication: app, configuration: config, asIcon: false)
        let visible = TPSettingsApplication(image: UIImage(), title: "A", bundleID: "a", isSystem: false,
            isCustom: false, isEnabled: false, connection: .connected)
        let sibling = try TPCardViewController(checkingApplication: visible, configuration: config, asIcon: false)
        try pin(0)
        try stack.addCard(first)
        try release()
        try check(stack.floatingCards.isEmpty && launched == good, "Stale shortcut admitted its replacement window")
        try stack.addCard(sibling)
        let mixed: [TPRingItem.ID] = [.window(first.floatingID), .window(sibling.floatingID),
            .shortcut("c"), .shortcut("d"), .shortcut("e"), .shortcut("b")]
        try check(launched == good && ring.items(in: stack).map(\.id) == mixed && selection.managerCount == 6,
                  "Window insertion reused a shortcut index, hid a sibling, or duplicated the shortcut")
        try pin(0)
        try check(!TPSystemRingInput.selectsItem(ring.items(in: stack), pinned: selection.hasPinnedSelection,
            index: selection.selectedIndex), "Blank first slot borrowed its sibling's icon")
        try release()
        try check(stack.floatingCards.isEmpty && launched == good, "Blank window slot selected another item")
        try pin(1)
        try check(first.floatingID != sibling.floatingID && TPSystemRingInput.selectsItem(ring.items(in: stack),
            pinned: selection.hasPinnedSelection, index: selection.selectedIndex), "Visible sibling was not selectable")
        try release()
        try check(launched == good && stack.floatingCards.count == 1 && stack.floatingCards.first === sibling,
                  "Window prefix lost its old slot")
        try pin(2); try release()
        try check(launched == good + ["c:1"] && stack.floatingCards.first === sibling,
                  "Shortcut invoked the ordinary window switch")
        try stack.removeCard(sibling)
        try stack.removeCard(first)
        try check(ring.items(in: stack).first?.id == .shortcut("a"), "Closing the last card lost its shortcut")

        var failures = 0
        let bad = TPSystemRingInput(owner: selection, stack: stack, catalog: {
            failures += 1
            return records + [records[0]]
        }, launchShortcut: { _, _, _, _, _ in throw Failure.assertion("Bad catalog launched") })
        pan.sample = CGPoint(x: 15, y: 730)
        for _ in 0..<2 {
            for event in [TPSystemRingInput.Event.hit, .admit, .down, .cancel] {
                try bad.receive(event, recognizer: pan, touch: touch, state: .possible,
                    participantActive: true, hitPoint: event == .hit ? pan.sample : nil)
                if event == .down {
                    try check(selection.ownsLiveSequence(pan) && !selection.edge && selection.managerCount == 0,
                              "Bad catalog did not admit the left drag with shortcuts closed")
                }
            }
        }
        try check(failures == 1 && selection.managerCount == 0, "Catalog failed open or retried without backoff")
        var orientations: [String: Int] = [:]
        let apps = try TPRuntimeSettingsEntry.settingsApplications(records, launchOrientations: &orientations)
        try store.refreshRuntimeApplications(apps)
        input.acceptLaunchOrientations(orientations)
        try pin(0); input.retire(); try release()
        try check(selection.isRetiredFromHost && reads == 1 && launched == good + ["c:1"], "Retired input dispatched")
        print("TWINPANE_RING_SHORTCUT_PASS catalog=fixture dispatch=fixture systemLaunch=false")
    }
}
