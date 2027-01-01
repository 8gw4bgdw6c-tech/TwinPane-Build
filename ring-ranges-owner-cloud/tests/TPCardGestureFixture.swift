import UIKit

// Real production TPCardViewController -> Root -> UIHostingController/Renderer ->
// TPNativeCanvasView. Only the embedded application/remote Scene reply is a fixture.
// No gesture handler is invoked from this controller or its telemetry timer.
@MainActor
final class TPCardGestureFixture: UIViewController {
    private let stack = TPWindowStackController()
    private var card: TPCardViewController?
    private var native: UIView?
    private var sceneFixture: TPActionSceneFixture?
    private var settings: TPSettingsStore?
    private let telemetry = UILabel()
    private var timer: Timer?
    private var clicks = 0
    private weak var scroller: UIScrollView?

    static func makeIfRequested() -> UIViewController? {
        ProcessInfo.processInfo.environment["TP_CARD_UI_FIXTURE"] == "1" ? TPCardGestureFixture() : nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        addChild(stack)
        stack.view.frame = view.bounds
        stack.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(stack.view)
        stack.didMove(toParent: self)
        telemetry.numberOfLines = 0
        telemetry.font = .monospacedSystemFont(ofSize: 9, weight: .regular)
        telemetry.accessibilityIdentifier = "tp.card.fixture.state"
        telemetry.isUserInteractionEnabled = false
        view.addSubview(telemetry)
        let toggle = UIButton(type: .system)
        toggle.setTitle("Toggle sides", for: .normal)
        toggle.accessibilityIdentifier = "tp.card.fixture.toggle-sides"
        toggle.addTarget(self, action: #selector(toggleSides), for: .touchUpInside)
        toggle.frame = CGRect(x: 20, y: 65, width: 130, height: 40)
        view.addSubview(toggle)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        telemetry.frame = CGRect(x: 8, y: view.bounds.height - 100, width: view.bounds.width - 16, height: 90)
    }

    private var mountAttempted = false
    private weak var handle: TPRingEdgeHandleView?
    private var testsHandle: Bool { ProcessInfo.processInfo.environment["TP_CARD_HANDLE"] == "1" }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let scene = view.window?.windowScene, scene.activationState != .foregroundActive {
            NotificationCenter.default.addObserver(self, selector: #selector(mountWhenActive),
                name: UIScene.didActivateNotification, object: scene)
            return
        }
        mountWhenActive()
    }

    @objc private func mountWhenActive() {
        guard !mountAttempted, let scene = view.window?.windowScene,
              scene.activationState == .foregroundActive else { return }
        mountAttempted = true
        print("TWINPANE_FIXTURE_ADMISSION session=\(scene.session.persistentIdentifier) sceneState=\(scene.activationState.rawValue) uptime=\(ProcessInfo.processInfo.systemUptime)")
        do {
            try mount()
            timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.sample() }
            }
        } catch { telemetry.text = "ERROR=\(error)" }
    }

    private func applicationContent(size: CGSize) -> UIView {
        let root = UIView(frame: CGRect(origin: .zero, size: size))
        root.backgroundColor = .systemTeal
        let scroll = UIScrollView(frame: root.bounds)
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.contentSize = CGSize(width: size.width, height: size.height * 3)
        scroll.accessibilityIdentifier = "tp.card.fixture.native-scroll"
        root.addSubview(scroll)
        let button = UIButton(type: .system)
        button.frame = CGRect(x: 40, y: size.height * 0.45, width: size.width - 80, height: 50)
        button.setTitle("Native click", for: .normal)
        button.accessibilityIdentifier = "tp.card.fixture.native-button"
        button.addTarget(self, action: #selector(clicked), for: .touchUpInside)
        scroll.addSubview(button)
        scroller = scroll
        return root
    }

    private func mount() throws {
        let store: TPSettingsStore
        let destination: TPWindowStackController
        if testsHandle {
            guard let space = view.window?.windowScene else { throw TPConfigurationError.invalid("missing test Scene") }
            try TPRuntimeWindowHost.bindActiveScene(space, statusBarClass: nil)
            let roots = space.windows.compactMap { $0.rootViewController as? TPWindowStackController }
            guard roots.count == 1, let live = roots.first,
                  let mounted = try TPRuntimeWindowHost.mountedRingSettings(),
                  let ring = live.children.compactMap({ $0 as? TPRuntimeRingController }).first,
                  let root = ring.view as? TPRuntimeRingRootView, let edge = root.edgeHandles,
                  edge.window === live.view.window, mounted.preferences.singleTapMinimize else {
                throw TPConfigurationError.invalid("expected the mounted, single-tap runtime and its own edge")
            }
            handle = edge
            store = mounted
            destination = live
        } else {
            let local = try TPWindowPreferences(customRatioEnabled: false, ratioWeight: 17,
                customDampingEnabled: false, damping: 1.1, fourEdges: true, leftCornerEnabled: true)
            store = try TPSettingsStore(preferences: local, applications: [], headerApplicationIDs: [])
            destination = stack
        }
        let prefs = store.preferences
        settings = store
        let bounds = destination.view.bounds
        let radius = Double(ProcessInfo.processInfo.environment["TP_CARD_RADIUS"] ?? "36") ?? 36
        let owner: TPCardViewController
        if ProcessInfo.processInfo.environment["TP_CARD_SCENE"] == "1" {
            let id = "fixture.twinpane.card-gesture"
            let scene = TPActionSceneFixture()
            scene.clientBundle = id; scene.isValid = true; scene.isActive = true
            scene.contentState = 2; scene.listed = true; scene.hosting = true
            scene.acceptsFullscreen = true
            let host = try scene.makeTestHost()
            guard let window = view.window else {
                throw TPConfigurationError.invalid("card fixture needs an attached window")
            }
            // Leave room below the fullscreen test's Home edge for a full downward stroke.
            let canvas = testsHandle ? bounds.insetBy(dx: 0, dy: 100) :
                bounds.divided(atDistance: bounds.height * 0.55, from: .minYEdge).slice
            let config = try TPRuntimeLaunchConfiguration.make(preferences: prefs, orientation: 1,
                screenBounds: window.screen.bounds, canvasBounds: canvas, cornerRadius: radius)
            let app = TPSettingsApplication(image: nil, title: id, bundleID: id, isSystem: false,
                isCustom: false, isEnabled: false, connection: .connected)
            owner = try TPCardViewController(checkingApplication: app, configuration: config,
                asIcon: false, checkingHost: host)
            owner.checkActivity(.running)
            sceneFixture = scene
            native = host.view
        } else {
            let reference = CGSize(width: 300, height: 420)
            let width: CGFloat = 210, height: CGFloat = 294
            let config: NSDictionary = [
                "referenceWidth": 300.0, "referenceHeight": 420.0,
                "availableX": Double(bounds.minX), "availableY": Double(bounds.minY),
                "availableWidth": Double(bounds.width), "availableHeight": Double(bounds.height),
                "initialX": Double(bounds.midX - width / 2), "initialY": Double(bounds.midY - height / 2),
                "initialWidth": Double(width), "initialHeight": Double(height),
                "cornerRadius": radius, "gestureWidth": 28.0, "minimumScale": 0.3, "maximumScale": 1.0,
                "springDamping": 1.1, "fourEdges": true, "splitCorners": true,
                "singleTapMinimize": prefs.singleTapMinimize, "hapticEnabled": false, "ratioToggleEnabled": false
            ]
            let content = applicationContent(size: reference)
            owner = try TPCardViewController(contentView: content, configuration: config)
            native = content
        }
        owner.observeDamping(from: store)
        try destination.addCard(owner)
        card = owner
        sample()
    }

    @objc private func clicked() { clicks += 1; sample() }
    @objc private func toggleSides() {
        guard let settings else { return }
        do {
            try settings.apply(.setOption(id: TPSettingsCatalog.ID.fourEdges.rawValue,
                value: .flag(!settings.preferences.fourEdges)))
        } catch { telemetry.text = "ERROR=\(error)" }
    }

    private func sample() {
        guard let card else { return }
        let f: CGRect
        if let native, let wrapper = native.superview as? TPNativeCanvasView,
           let canvas = card.parent?.viewIfLoaded, wrapper.window === canvas.window {
            f = wrapper.convert(wrapper.bounds, to: canvas)
        } else { f = .zero }
        telemetry.text = String(format: "x=%.3f;y=%.3f;w=%.3f;h=%.3f;mini=%d;retired=%d;click=%d;scroll=%.3f;full=%ld;four=%d",
            Double(f.minX), Double(f.minY), Double(f.width), Double(f.height),
            card.isWindowMiniaturized ? 1 : 0, card.isRetired ? 1 : 0, clicks,
            Double(scroller?.contentOffset.y ?? 0), sceneFixture?.fullscreenRequests ?? 0,
            settings?.preferences.fourEdges == true ? 1 : 0) + ";" + card.checkedRelease
        telemetry.text?.append(";active=\(view.window?.windowScene?.activationState == .foregroundActive ? 1 : 0)")
        if let root = card.viewIfLoaded as? TPCardRootView {
            telemetry.text?.append(";" + root.hitProbe)
        }
        if let handle, let live = card.parent as? TPWindowStackController, let root = card.viewIfLoaded,
           let right = handle.input.handleRects.first(where: { $0.midX > handle.bounds.midX }) {
            let same = root.window === handle.window && root.superview === live.view &&
                live.ringWindowSnapshot().map(\.id) == [card.floatingID] && native?.isDescendant(of: root) == true
            let off = root.hitTest(CGPoint(x: root.bounds.midX, y: root.bounds.midY), with: nil) == nil
            telemetry.text?.append(";gripX=\(right.midX);gripY=\(right.midY);same=\(same ? 1 : 0);withdrawn=\(card.floatingWithdrawn ? 1 : 0);inputOff=\(off ? 1 : 0);\(handle.input.handleProbe)")
        }
    }

    deinit { timer?.invalidate() }
}
