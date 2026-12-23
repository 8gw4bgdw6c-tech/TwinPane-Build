import UIKit
import SwiftUI

/// Compile into the iOS test host with TwinPane sources. Use an empty, attached
/// stack on the main thread, not the live overlay. No synthetic UITouch events.
@MainActor enum TPCardHandleUIKitChecks {
    enum Failure: Error { case assertion(String) }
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
        for four in [false, true] {
            let prefs = try TPWindowPreferences(customRatioEnabled: false, ratioWeight: 17,
                customDampingEnabled: false, damping: 1.1, fourEdges: four)
            let config = try TPRuntimeLaunchConfiguration.make(preferences: prefs, orientation: 1,
                screenBounds: screen, canvasBounds: canvas.bounds)
            let values = try TPWindowConfiguration(config)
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
            func edge(_ p: CGPoint) throws {
                guard let v = hit(p), (v === host.view || v.isDescendant(of: host.view)),
                      v !== wrapper, !v.isDescendant(of: wrapper) else {
                    throw Failure.assertion("edge missed SwiftUI subtree at \(p); actual \(String(describing: hit(p)))")
                }
            }
            try check(hit(CGPoint(x:f.midX, y:f.midY)) === button, "native center stolen")
            try check(hit(CGPoint(x:f.minX+1, y:f.midY)) === button, "native side stolen")
            let gap = band > 16 ? (16 + band) / 2 : band / 2
            try edge(CGPoint(x:f.midX, y:f.minY-gap))
            try edge(CGPoint(x:f.midX-f.width/4, y:f.maxY+gap))
            let side = CGPoint(x:f.minX-gap, y:f.midY)
            if four { try edge(side) } else { try check(hit(side) == nil, "side indent blocked") }
            try check(hit(CGPoint(x:f.midX, y:f.minY-band-1)) == nil, "outside blocked")
            try check(hit(CGPoint(x:f.minX-band+1, y:f.minY-band+1)) == nil, "rounded cutout blocked")
            card.withdrawFloating()
            try check(hit(CGPoint(x:f.midX, y:f.minY-gap)) == nil, "withdrawn card intercepted edge")
            try stack.removeCard(card)
            modes += 1
        }
        return modes
    }
}
