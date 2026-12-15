import UIKit
import SwiftUI
import Foundation

@main
enum CloudMain {
    static func main() {
        UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil,
                          NSStringFromClass(CloudTestDelegate.self))
    }
}

@MainActor
final class CloudTestDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
        Task { @MainActor in
            let result: [String: Any]
            let code: Int32
            do {
                let count = try RingOwnedChecks.run()
                try renderMotionSamples()
                try await checkHostedContent(in: window)
                try await checkLaunchBanner(in: window)
                result = ["status": "REAL_IOS_SIMULATOR_STATE_ASSERTIONS_PASS", "assertions": count,
                          "mainThread": Thread.isMainThread, "simulator": true,
                          "systemVersion": UIDevice.current.systemVersion,
                          "bundleID": Bundle.main.bundleIdentifier!]
                code = 0
            } catch {
                result = ["status": "REAL_IOS_SIMULATOR_STATE_ASSERTIONS_FAILED",
                          "error": String(reflecting: error), "mainThread": Thread.isMainThread]
                code = 1
            }
            do {
                let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
                try data.write(to: documents.appendingPathComponent("cloud-result.json"), options: .atomic)
                print(String(data: data, encoding: .utf8)!)
                fflush(stdout)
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
    let area = button.convert(button.bounds, to: region)
    let center = CGPoint(x: area.midX, y: area.midY)
    let corners = [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY),
                   CGPoint(x: area.minX, y: area.maxY), CGPoint(x: area.maxX, y: area.maxY)]
    func hit(_ local: CGPoint) -> UIView? { window.hitTest(region.convert(local, to: window), with: nil) }
    let rect = region.contentPath.boundingRect
    let top = CGPoint(x: rect.midX, y: rect.minY - 6)
    let bottom = CGPoint(x: rect.midX, y: rect.maxY + 6)
    let label = CGPoint(x: rect.midX - 35, y: center.y)
    // With four edges enabled the path fills the outer rounded rectangle behind the canvas.
    guard corners.allSatisfy({ region.contentPath.contains($0) && rect.insetBy(dx: 2, dy: 2).contains($0) }),
          !region.contentPath.contains(rect.origin), region.edgePath.contains(top), region.edgePath.contains(bottom),
          hit(center) === button, hit(label) === native, hit(top) !== button, hit(bottom) !== button,
          root.hitTest(.zero, with: nil) == nil else {
        throw RingOwnedChecks.Failure.assertion("Launch banner input mismatch: \(area), \(rect), center=\(String(describing: hit(center))), label=\(String(describing: hit(label)))")
    }
    card.checkSceneEvent(token, state: 1)
    try await settle()
    guard card.checkedNotice?.phase == .content, let next = descendant(UIButton.self, in: root),
          next !== button, hit(center) === next else { throw RingOwnedChecks.Failure.assertion("Old control survived phase change") }
    card.withdrawFloating()
    try await settle()
    guard descendant(UIButton.self, in: root) == nil, root.hitTest(root.convert(center, from: region), with: nil) == nil else {
        throw RingOwnedChecks.Failure.assertion("Hidden launch button intercepted touch")
    }
    card.presentFloating(from: nil)
    try await settle()
    guard descendant(UIButton.self, in: root) != nil else { throw RingOwnedChecks.Failure.assertion("Missing restored feedback") }
    card.checkSceneEvent(token, transaction: nil)
    try await settle()
    guard card.floatingActivity == .running, descendant(UIButton.self, in: root) == nil,
          native.superview === canvas, native.window === window, hit(center) === native else {
        throw RingOwnedChecks.Failure.assertion("Content did not regain the button area")
    }
    try stack.removeCard(card)
    guard card.isRetired, root.superview == nil, native.superview == nil else {
        throw RingOwnedChecks.Failure.assertion("Banner fixture did not retire")
    }
    print("TWINPANE_FEEDBACK_HIT_PASS timer=main button=true content=true sameCanvas=true simulatedScene=true")
}
