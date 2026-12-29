import UIKit
import SwiftUI

// Same target as RingOwnedChecks; use a separate count for these cases.
// Samples enter the real Swift router, not a system recognizer or a live window.
@MainActor
enum TPEdgeRangeChecks {
    private final class Pan: UIPanGestureRecognizer {
        var point = CGPoint.zero
        override func location(in view: UIView?) -> CGPoint { point }
    }

    // Isolated original-format suite, validated fixture catalog, real ring projection.
    private static func checkApplicationOrder(_ check: (Bool, String) throws -> Void) throws {
        let domain = "com.twinpane.test.apps.\(UUID().uuidString)"
        guard let suite = UserDefaults(suiteName: domain) else { throw TPSettingsInputError.invalid("Apps suite") }
        func open() throws -> TPSettingsStore {
            let bridge = try TPOriginalPreferences(suite: UserDefaults(suiteName: domain), keyboardSuite: suite)
            return try TPSettingsStore(preferences: bridge.bootstrapWindowPreferences(displayMinimum: 400),
                applications: [], headerApplicationIDs: [], preferencesURL: nil, originalBridge: bridge, displayMinimum: 400)
        }
        let empty = try open()
        try check(TPOriginalPreferences.suiteName == "com.twinpane.settings" &&
                  TPOriginalPreferences.builtinKeyboardSuiteName == "com.twinpane.settings.builtinkeyboard" &&
                  empty.preferences.shortcutApplicationIDs.isEmpty &&
                  suite.object(forKey: "Apps") == nil, "A missing Apps key must not seed default icons")
        var ids = (0..<26).map { "test.order.\($0)" }
        let first = ids[0], last = ids[25], hidden = ids[4]
        let raw = "  " + ids.joined(separator: "  ") + " " + first + " "
        suite.set(raw, forKey: "Apps")
        let store = try open()
        try check(store.preferences.shortcutApplicationIDs == ids && store.snapshot.headerApplicationIDs.isEmpty,
                  "Cold Apps order, spacing, duplicate handling or pending directory")
        try store.refreshRuntimeApplications([])
        try check(suite.string(forKey: "Apps") == raw && store.preferences.shortcutApplicationIDs == ids,
                  "An unready catalog rewrote the persisted data")
        let image = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { context in
            context.cgContext.setFillColor(UIColor.black.cgColor)
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        let records: [[String: Any]] = ids.reversed().map { id in
            ["bundleIdentifier": id, "displayName": id, "isSystem": false, "launchOrientation": 1, "image": image]
        }
        let partial = records.filter { ($0["bundleIdentifier"] as? String) != hidden }
        let stack = TPWindowStackController()
        let owner = try TPRingSelectionOwner.initial(settings: store, stack: stack, minimum: 400, maximum: 800)
        owner.ring.launchOrientations = try TPRuntimeSettingsEntry.refreshApplications(in: store,
            catalog: { partial }, whileCurrent: { true })
        let visible = ids.filter { $0 != hidden }
        try check(store.snapshot.headerApplicationIDs == visible && suite.string(forKey: "Apps") == raw,
                  "The catalog must not alphabetize or discard unresolved choices")
        try check(owner.ring.items(in: stack).map(\.id) == visible.map { TPRingItem.ID.shortcut($0) },
                  "The live ring must use the same saved order as the editor")
        let revision = store.snapshot.revision
        let layout = TPSettingsHeroProjection(size: CGSize(width: 205, height: 128), count: visible.count,
                                              preferences: store.preferences)
        let frame = CGRect(origin: .zero, size: layout.canvas)
        try check(layout.centers.count == 25 && layout.iconSize > 0 && layout.iconSize < 48 &&
                  layout.centers.allSatisfy { frame.contains($0) }, "Projected icons clipped or capped at 18")
        let start = layout.centers[0], end = layout.centers[24]
        var submitted: [TPSettingsAction] = []
        let editor = TPSettingsHero(applications: store.snapshot.applications, orderedIDs: store.snapshot.headerApplicationIDs,
                                  preferences: store.preferences, revision: revision, onAction: { submitted.append($0) })
        let hero = editor.frame(width: 205, height: 128).background(Color.white)
        let renderer = ImageRenderer(content: hero)
        renderer.scale = 1
        let pixel = CGRect(x: end.x.rounded(.down), y: end.y.rounded(.down), width: 1, height: 1)
        guard let sample = renderer.uiImage?.cgImage?.cropping(to: pixel),
              let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let pixels = ctx.data else { throw TPSettingsInputError.invalid("Cannot render hero projection") }
        ctx.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        try check(pixels.load(as: UInt8.self) < 80, "The projected 25th icon is missing from the actual hero")
        let quarter = try store.preferences.setting("carrierShape", to: .choice("quarter"))
        let sector = TPSettingsHeroProjection(size: CGSize(width: 393, height: 260), count: 25, preferences: quarter)
        try check(sector.centers.enumerated().allSatisfy { index, point in
            if index == 0 { return true }
            let origin = sector.centers[0]
            return sector.placement(from: 0, translation: CGSize(width: point.x-origin.x, height: point.y-origin.y)).target == index
        }, "Quarter-circle slots do not match their scaled targets")
        let preview = layout.placement(from: 0, translation: CGSize(width: end.x-start.x, height: end.y-start.y))
        try check(preview.target == 24 && abs(preview.center.x-end.x) < 0.001 && abs(preview.center.y-end.y) < 0.001,
                  "A scaled cross-ring drop used the wrong coordinate space")
        try check(layout.placement(from: 0, translation: .zero).target == nil &&
                  layout.placement(from: 0, translation: CGSize(width: -500, height: 0)).target == nil &&
                  layout.placement(from: 0, translation: CGSize(width: -start.x, height: -start.y)).target == nil,
                  "Return, outside and empty positions must cancel")
        try check(store.snapshot.revision == revision && suite.string(forKey: "Apps") == raw,
                  "Preview committed before a drop")
        var rejected = false
        do { try store.apply(.swapApplicationShortcuts(source: first, target: hidden, revision: revision)) }
        catch TPSettingsInputError.invalid(_) { rejected = true }
        try check(rejected && store.snapshot.revision == revision && suite.string(forKey: "Apps") == raw,
                  "An unavailable target accepted a drop")
        editor.drop(from: 0, translation: .zero, in: layout)
        editor.drop(from: 0, translation: CGSize(width: -500, height: 0), in: layout)
        editor.drop(from: 0, translation: CGSize(width: end.x-start.x, height: end.y-start.y), in: layout)
        guard submitted.count == 1, let drop = submitted.first,
              case let .swapApplicationShortcuts(from, to, rev) = drop, from == first, to == last, rev == revision else {
            throw TPSettingsInputError.invalid("Hero drop identity or submission count")
        }
        try store.apply(drop)
        ids.swapAt(0, 25)
        let swapped = ids.filter { $0 != hidden }
        try check(store.snapshot.revision == revision + 1 && store.preferences.shortcutApplicationIDs == ids &&
                  store.snapshot.headerApplicationIDs == swapped && suite.string(forKey: "Apps") == ids.joined(separator: " "),
                  "Swap must publish once and retain the hidden entry at its original position")
        try check(owner.ring.items(in: stack).map(\.id) == swapped.map { TPRingItem.ID.shortcut($0) },
                  "Live shortcut projection reused a stale revision")
        rejected = false
        do { try store.apply(drop) } catch TPSettingsInputError.invalid(_) { rejected = true }
        try check(rejected && store.snapshot.revision == revision + 1, "Stale drag was replayed")
        try store.apply(.swapApplicationShortcuts(source: first, target: first, revision: revision + 1))
        try check(store.snapshot.revision == revision + 1, "Dropping in place must be a no-op")
        let restored = try open()
        try check(restored.preferences.shortcutApplicationIDs == ids && restored.snapshot.applications.isEmpty,
                  "A fresh store lost the edited Apps order")
        _ = try TPRuntimeSettingsEntry.refreshApplications(in: restored, catalog: { records }, whileCurrent: { true })
        try check(restored.snapshot.headerApplicationIDs == ids, "Returning app must recover its position")
        try restored.apply(.setApplicationShortcut(bundleID: last, enabled: false))
        ids.removeFirst()
        try check(suite.string(forKey: "Apps") == ids.joined(separator: " "), "Removing a choice lost relative order")
        try restored.apply(.setApplicationShortcut(bundleID: last, enabled: true))
        ids.append(last)
        try check(restored.snapshot.headerApplicationIDs == ids && suite.string(forKey: "Apps") == ids.joined(separator: " "),
                  "Re-adding a choice must append once to Apps")
        let before = restored.snapshot.revision
        suite.set(hidden, forKey: "Apps")
        rejected = false
        do { try restored.apply(.swapApplicationShortcuts(source: first, target: last, revision: before)) }
        catch TPSettingsInputError.invalid(_) { rejected = true }
        try check(rejected && restored.snapshot.revision == before && restored.preferences.shortcutApplicationIDs == ids &&
                  suite.string(forKey: "Apps") == hidden, "A stale owner overwrote a newer suite value")
        let single = try open()
        _ = try TPRuntimeSettingsEntry.refreshApplications(in: single, catalog: { records }, whileCurrent: { true })
        try single.apply(.setApplicationShortcut(bundleID: hidden, enabled: false))
        try check(single.preferences.shortcutApplicationIDs.isEmpty && suite.string(forKey: "Apps") == "",
                  "Explicitly removing the last choice must serialize an empty string")
        suite.set(ids.joined(separator: " "), forKey: "Apps")
        restored.retireHostWrites()
        rejected = false
        do { try restored.apply(.swapApplicationShortcuts(source: first, target: last, revision: before)) }
        catch TPSettingsInputError.invalid(_) { rejected = true }
        try check(rejected && restored.snapshot.revision == before && suite.string(forKey: "Apps") == ids.joined(separator: " "),
                  "Retired host accepted a drop")
        suite.set([first, last], forKey: "Apps")
        rejected = false
        do { _ = try open() } catch TPSettingsInputError.invalid(_) { rejected = true }
        try check(rejected && suite.stringArray(forKey: "Apps") == [first, last],
                  "An unknown Apps storage format must be rejected without rewriting")
    }

    static func run(_ check: (Bool, String) throws -> Void) throws {
        try checkApplicationOrder(check)
        let defaults = try TPWindowPreferences(customRatioEnabled: false, ratioWeight: 18,
            customDampingEnabled: false, damping: 1.1, fourEdges: false)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("edges-\(UUID()).json")
        func open() throws -> TPSettingsStore {
            try TPSettingsStore(preferences: defaults, applications: [], headerApplicationIDs: [], preferencesURL: file)
        }
        let store = try open()
        let id = TPSettingsCatalog.ID.triggerEdge.rawValue
        func set(_ right: Bool, _ center: Double, _ length: Double) throws {
            try store.apply(.setOption(id: id, value: .edgeRange(right: right, center: center, length: length)))
        }
        let stack = TPWindowStackController()
        let owner = try TPRingSelectionOwner.initial(settings: store, stack: stack, minimum: 400, maximum: 800)
        let input = TPSystemRingInput(owner: owner, stack: stack)
        let pan = Pan(target: nil, action: nil), contact = NSObject()
        stack.view.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        stack.view.addGestureRecognizer(pan)
        func hit(_ x: CGFloat, _ y: CGFloat, _ expected: Bool, _ direction: Int = 1) throws {
            defer { input.interrupt() }
            owner.presentation.orientationRawValue = direction
            pan.point = CGPoint(x: x, y: y)
            for event in [TPSystemRingInput.Event.hit, .admit, .down] {
                try input.receive(event, recognizer: pan, touch: contact, state: .possible,
                                  participantActive: true, hitPoint: event == .hit ? pan.point : nil)
            }
            try check(owner.ownsLiveSequence(pan) == expected, "hit \(pan.point) direction \(direction)")
        }
        // The inner grip owns movement. The body adjusts both dimensions,
        // irrespective of which end was grabbed.
        let canvas = CGSize(width: 400, height: 800)
        let drags: [(Double, Double, Double, Double)] = [
            (400, 80, 0.6, 0.5), (400, -900, 0.25, 0.5), (400, 900, 0.75, 0.5),
            (204, -80, 0.5, 0.6), (596, 80, 0.5, 0.4),
            (204, 900, 0.5, 0.15), (596, -900, 0.5, 1),
            (380, -80, 0.5, 0.6), (420, 900, 0.5, 0.15)
        ]
        for (start, delta, position, extent) in drags {
            let result = TPEdgeRangeBar.adjusted(center: 0.5, length: 0.5, width: 30, right: false,
                direction: 1, canvas: canvas, moving: start == 400, first: .zero,
                translation: CGSize(width: 9, height: CGFloat(delta)), widthRange: 12...88)
            try check(abs(result.center - position) < 1e-12 && abs(result.length - extent) < 1e-12 &&
                      result.width == (start == 400 ? 30 : 39), "Wrong drag at \(start)")
            try set(false, result.center, result.length)
        }
        for (delta, expected) in [(8.0,22.0), (-12,42), (100,12), (-110,88)] {
            let result = TPEdgeRangeBar.adjusted(center: 0.85, length: 0.2, width: 30, right: true,
                direction: 1, canvas: canvas, moving: false, first: .zero,
                translation: CGSize(width: CGFloat(delta), height: -240), widthRange: 12...88)
            try check(result.width == expected && result.center == 0.85 && abs(result.length - 0.3) < 1e-12,
                      "Right edge inward/outward drag or lower limit")
        }
        for right in [false, true] {
            for (direction, dx, dy) in [(1, 6, -80), (3, 40, 6), (4, -40, -6)] {
                let first = CGSize(width: 9, height: -7)
                let end = CGSize(width: CGFloat(9 + dx), height: CGFloat(-7 + dy))
                let body = TPEdgeRangeBar.adjusted(center: 0.25, length: 0.5, width: 30, right: right,
                    direction: direction, canvas: canvas, moving: false, first: first, translation: end, widthRange: 12...88)
                try check(body.center == 0.25 && abs(body.length - 0.6) < 1e-12 && body.width == (right ? 24 : 36),
                          "Body must preserve center and use the first translation as its origin")
                let grip = TPEdgeRangeBar.adjusted(center: 0.6, length: 0.4, width: 30, right: right,
                    direction: direction, canvas: canvas, moving: true, first: first, translation: end, widthRange: 12...88)
                try check(abs(grip.center - 0.5) < 1e-12 && grip.length == 0.4 && grip.width == 30,
                          "Center grip modified the original size or moved in the wrong direction")
            }
            let upper = TPEdgeRangeBar.adjusted(center: 0.25, length: 0.4, width: 30, right: right,
                direction: 1, canvas: canvas, moving: false, first: .zero,
                translation: CGSize(width: 0, height: -1600), widthRange: 12...88)
            try check(upper.center == 0.25 && upper.length == 1.5, "Unexpected symmetric length cap")
        }
        let commitFile = FileManager.default.temporaryDirectory.appendingPathComponent("edge-commit-\(UUID()).json")
        let commitStore = try TPSettingsStore(preferences: defaults, applications: [], headerApplicationIDs: [], preferencesURL: commitFile)
        let finalValue = TPEdgeRangeBar.adjusted(center: defaults.edgeRegions.leftPositionFraction,
            length: defaults.edgeRegions.leftLengthFraction, width: defaults.edgeRegions.width, right: false,
            direction: 1, canvas: canvas, moving: true, first: .zero,
            translation: CGSize(width: 0, height: -240), widthRange: 8...64)
        try check(abs(finalValue.center - 0.6) < 1e-12 && finalValue.length == 0.2,
                  "Final DragGesture translation did not move the bottom grip to center")
        try commitStore.apply(.setOption(id: id,
            value: .edgeRange(right: false, center: finalValue.center, length: finalValue.length)))
        let commitReadback = try TPSettingsStore(preferences: defaults, applications: [],
            headerApplicationIDs: [], preferencesURL: commitFile)
        let committedRect = commitReadback.preferences.edgeRegions.rectangles(
            longSide: 800, shortSide: 400, direction: 1, side: .left)[0]
        try check(abs(commitReadback.preferences.edgeRegions.leftPositionFraction - 0.6) < 1e-12 &&
                  commitReadback.preferences.edgeRegions.leftLengthFraction == 0.2 &&
                  abs(Double(committedRect.minY) - 400) < 1e-9,
                  "Committed edge range reverted to its bottom default after reopening")
        try store.apply(.setOption(id: id, value: .resetEdgeRanges))
        try hit(15, 730, true)
        try hit(15, 200, false)
        try set(false, 0.25, 0.5)
        try hit(15, 730, false)
        try hit(15, 200, true)
        try hit(31, 200, false)
        try hit(385, 680, true)
        try set(true, 0.75, 0.15)
        try hit(385, 680, false)
        try hit(385, 600, true)
        try hit(350, 15, true, 3)
        try hit(350, 15, false, 4)
        try hit(100, 785, true, 3)
        try hit(150, 785, false, 3)
        try hit(150, 785, true, 4)
        try hit(300, 15, true, 4)
        func setWidth(_ value: Double) throws {
            try store.apply(.setOption(id: id, value: .edgeWidth(value)))
        }
        try setWidth(8)
        try hit(7, 200, true)
        try hit(9, 200, false)
        try hit(391, 600, false)
        try setWidth(64)
        try hit(63, 200, true)
        try hit(65, 200, false)
        try hit(337, 600, true)
        try hit(350, 63, true, 3)
        try hit(350, 65, false, 3)
        try setWidth(31)
        try check(store.preferences.forLaunch(of: "test") == defaults, "Range invalidated pending launch")
        let saved = store.preferences.edgeRegions
        try check(saved.leftLengthFraction == 0.5 && saved.leftPositionFraction == 0.25 &&
                  saved.rightLengthFraction == 0.15 && saved.rightPositionFraction == 0.75,
                  "Left and right edits must be independent")
        for direction in [1, 3, 4] {
            let expected = saved.rectangles(longSide: 800, shortSide: 400, direction: direction, side: .both)
            let actual = [false, true].map { right in
                TPEdgeRangeBar.frame(right: right, canvas: CGSize(width: 400, height: 800),
                    center: right ? saved.rightPositionFraction : saved.leftPositionFraction,
                    length: right ? saved.rightLengthFraction : saved.leftLengthFraction,
                    width: saved.width, direction: direction)
            }
            for index in 0..<2 {
                let a = actual[index], b = expected[index]
                try check(abs(Double(a.minX-b.minX)) < 1e-9 && abs(Double(a.minY-b.minY)) < 1e-9 &&
                          abs(Double(a.width-b.width)) < 1e-9 && abs(Double(a.height-b.height)) < 1e-9,
                          "Editor frame and live trigger differ in direction \(direction)")
            }
        }
        func assertBars(_ name: String, right: Bool) throws {
            let page = TPSettingsRoot(snapshot: store.snapshot, onAction: store.apply)
            let overlay = page.edgeOverlay(store.preferences).frame(width: 400, height: 800).background(Color.white)
            let renderer = ImageRenderer(content: overlay)
            renderer.scale = 1
            guard let image = renderer.uiImage, let cg = image.cgImage,
                  cg.width == 400, cg.height == 800, let png = image.pngData() else {
                throw TPSettingsInputError.invalid("Cannot render range editor")
            }
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            try png.write(to: folder.appendingPathComponent(name + ".png"))
            // Independent probes: left [0,31)x[0,400), right [369,400)x[540,660).
            // Stay off the rounded ends, grips and center glyphs.
            let probes: [(CGFloat, CGFloat, Bool)] = [(5,120,true),(35,120,false),(5,435,false),
                (395,570,right),(365,570,false),(395,510,false),(395,690,false)]
            for (x, y, dark) in probes {
                let pixel = CGRect(x: x, y: y, width: 1, height: 1)
                guard let sample = cg.cropping(to: pixel), let ctx = CGContext(data: nil, width: 1, height: 1,
                    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue), let data = ctx.data else {
                    throw TPSettingsInputError.invalid("Cannot sample range pixel")
                }
                ctx.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                let gray = data.load(as: UInt8.self)
                try check(dark ? gray < 100 : gray > 225, "Range \(name) at \(x),\(y) gray=\(gray)")
            }
        }
        try assertBars("editor-both", right: true)
        try store.apply(.setOption(id: id, value: .choice("1")))
        try assertBars("editor-left", right: false)
        try store.apply(.setOption(id: "fourEdges", value: .flag(true)))
        try hit(385, 600, false)
        try hit(15, 200, true)
        let reopened = try open()
        try check(reopened.preferences == store.preferences && reopened.preferences.edgeRegions == saved &&
                  reopened.preferences.ringEdge == .left && saved.width == 31, "Side, rebuild or reopen lost range")

        let data = try Data(contentsOf: file), revision = store.snapshot.revision
        for value in [Double.nan, .infinity, 7.999, 64.001] {
            var rejected = false
            do { try setWidth(value) } catch TPSettingsInputError.invalid(_) { rejected = true }
            try check(rejected, "Invalid width accepted: \(value)")
        }
        let invalid: [(Double, Double)] = [(.nan, 0.15), (.infinity, 0.15), (0.5, .nan), (0.5, .infinity),
            (0.5, 0.149), (0.5, 1.001), (0.074, 0.15), (0.926, 0.15), (0.49, 1)]
        for (center, length) in invalid {
            var rejected = false
            do { try set(false, center, length) } catch TPSettingsInputError.invalid(_) { rejected = true }
            try check(rejected, "Invalid range accepted: \(center), \(length)")
        }
        let unchanged = try Data(contentsOf: file)
        try check(revision == store.snapshot.revision && data == unchanged && store.preferences == reopened.preferences,
                  "Rejected change published or persisted")
        try set(false, Double(0.075).nextDown, 0.15)
        try check(store.preferences.edgeRegions.leftPositionFraction == 0.075, "Top rounding")
        try hit(15, 0, true)
        try set(false, Double(0.925).nextUp, 0.15)
        try check(store.preferences.edgeRegions.leftPositionFraction == 0.925, "Bottom rounding")
        try hit(0, 15, true, 3)
        let short = 1124.0 / 3
        let strip = store.preferences.edgeRegions.rectangles(longSide: 800, shortSide: short, direction: 4, side: .left)
        try check(strip.count == 1 && strip[0].minX >= 0 && Double(strip[0].maxX) <= short,
                  "Strip escaped a fractional-point screen")
        try set(false, 0.5, 1)
        try hit(15, 0, true)
        try hit(15, 799, true)
        try store.apply(.setOption(id: id, value: .resetEdgeRanges))
        let reset = try open()
        try check(reset.preferences.edgeRegions == defaults.edgeRegions && reset.preferences.ringEdge == .left &&
                  reset.preferences.fourEdges, "Reset failed to persist or erased unrelated settings")
        try hit(15, 200, false)
        try hit(15, 730, true)
        try hit(385, 730, false)

        guard var json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fields = json.removeValue(forKey: "edgeRegions") as? [String: Any] else {
            throw TPSettingsInputError.invalid("Missing encoded edgeRegions")
        }
        let decoder = JSONDecoder()
        func decode() throws -> TPWindowPreferences {
            try decoder.decode(TPWindowPreferences.self, from: JSONSerialization.data(withJSONObject: json))
        }
        let legacy = try decode()
        try check(legacy.edgeRegions == defaults.edgeRegions && legacy.ringEdge == .left && legacy.fourEdges,
                  "Legacy JSON did not restore correct defaults")
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        func rejectJSON(_ payload: Any) throws {
            json["edgeRegions"] = payload
            var rejected = false
            do { _ = try decode() }
            catch is DecodingError { rejected = true }
            catch is TPSettingsInputError { rejected = true }
            try check(rejected, "Corrupt region accepted: \(payload)")
        }
        try rejectJSON(NSNull())
        let corrupt: [(String, Any?)] = [("width", 65), ("width", 7), ("width", "NaN"), ("leftLengthFraction", nil),
            ("rightLengthFraction", 0.01), ("leftPositionFraction", 0.1), ("rightPositionFraction", 0.99),
            ("leftLengthFraction", "NaN"), ("rightPositionFraction", "Infinity")]
        for (key, value) in corrupt {
            var mutated = fields
            mutated[key] = value
            try rejectJSON(mutated)
        }
    }
}
