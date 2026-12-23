import UIKit

// Call on the simulator harness's visible window, outside a transition.
// This exercises the product canvas/owner with an opaque UIView, not a remote Scene.
@MainActor enum TPCardCornerChecks {
    enum Failure: Error { case check(String) }

    static func run(in window: UIWindow) throws -> Int {
        guard !window.isHidden else { throw Failure.check("invisible test window") }
        let fixture = UIView(frame: CGRect(x: 0, y: 0, width: 240, height: 240))
        fixture.backgroundColor = .green
        fixture.isUserInteractionEnabled = false
        window.addSubview(fixture)
        defer { fixture.removeFromSuperview() }
        let size = CGSize(width: 120, height: 200)
        let canvas = TPNativeCanvasView(referenceSize: size, cornerRadius: 24)
        fixture.addSubview(canvas)
        let hosted = UIView()
        hosted.backgroundColor = .red
        let owner = TPCardContent(hosted)
        owner.mount(in: canvas, revision: owner.revision)
        defer { owner.retire() }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(bounds: fixture.bounds, format: format)
        var count = 0
        func verify(_ radius: CGFloat, _ transform: CGAffineTransform) throws {
            canvas.center = CGPoint(x: 120, y: 120)
            canvas.transform = transform
            fixture.layoutIfNeeded()
            guard hosted.superview === canvas, hosted.frame == canvas.bounds,
                  hosted.layer.cornerRadius == 0, !hosted.clipsToBounds else {
                throw Failure.check("presenter view replaced or modified")
            }
            var drawn = false
            let image = renderer.image { _ in
                drawn = fixture.drawHierarchy(in: fixture.bounds, afterScreenUpdates: true)
            }
            guard drawn, let cg = image.cgImage else { throw Failure.check("snapshot unavailable") }
            func pixel(_ x: CGFloat, _ y: CGFloat, red: Bool) throws {
                let p = canvas.convert(CGPoint(x: x, y: y), to: fixture)
                let rect = CGRect(x: floor(p.x), y: floor(p.y), width: 1, height: 1)
                guard let sample = cg.cropping(to: rect),
                      let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                          bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
                      let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) else {
                    throw Failure.check("unreadable pixel")
                }
                ctx.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                guard bytes[red ? 0 : 1] > 200, bytes[red ? 1 : 0] < 50 else {
                    throw Failure.check("unexpected red/green \(bytes[0])/\(bytes[1]) at \(p), r=\(radius)")
                }
                count += 1
            }
            let b = canvas.bounds
            for x in [CGFloat(1), b.width - 1] {
                for y in [CGFloat(1), b.height - 1] { try pixel(x, y, red: radius == 0) }
            }
            try pixel(b.midX, b.midY, red: true)
            try pixel(b.midX, 2, red: true)
            guard canvas.clipsToBounds, canvas.layer.masksToBounds,
                  canvas.layer.cornerCurve == .continuous, canvas.layer.cornerRadius == radius else {
                throw Failure.check("native layer clip not applied")
            }
        }
        try verify(24, .identity)
        let resized = CGSize(width: 168, height: 112)
        canvas.updateContentSize(resized, cornerRadius: 32)
        owner.update(in: canvas, revision: owner.revision)
        try verify(32, CGAffineTransform(rotationAngle: .pi / 2).scaledBy(x: 0.75, y: 0.75))
        canvas.transform = .identity
        canvas.updateContentSize(resized, cornerRadius: 0)
        owner.update(in: canvas, revision: owner.revision)
        try verify(0, .identity) // negative control: no stale mask
        return count
    }
}
