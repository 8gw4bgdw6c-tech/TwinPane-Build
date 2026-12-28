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

    static func run(_ check: (Bool, String) throws -> Void) throws {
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
