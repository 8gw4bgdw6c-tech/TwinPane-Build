import UIKit
import SwiftUI

// FUTURE SIMULATOR: actual production host gate + UIKit conversion/hitTest.
// No physical UITouch / SpringBoard admission is asserted by this check.
@MainActor
enum TPTriggerBasisUIKitChecks {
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
                settings.isModifyingRing = true
                let blocked = !edge.point(inside: local, with: nil)
                settings.isModifyingRing = false
                guard blocked else { throw RingOwnedChecks.Failure.assertion("Settings gate bypassed") }
            }
        }
    }
}
