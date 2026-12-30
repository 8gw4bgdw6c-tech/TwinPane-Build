import UIKit
import SwiftUI
import Combine

// FUTURE SIMULATOR FIXTURE, NOT EXECUTED. Add this to the app target only.
// Scene delegate: if let fixture = try TPTriggerEditorFixture.makeIfRequested() {
//   window.rootViewController = fixture; window.makeKeyAndVisible(); return
// }
// In didFinishLaunching skip the existing Task/exit runner when this env is 1.
@MainActor
enum TPTriggerEditorFixture {
    static func makeIfRequested() throws -> UIViewController? {
        guard ProcessInfo.processInfo.environment["TP_EDGE_UI_FIXTURE"] == "1" else { return nil }
        let model = try Model()
        let direction = Int(ProcessInfo.processInfo.environment["TP_EDGE_DIRECTION"] ?? "1") ?? 1
        let host = UIHostingController(rootView: Screen(model: model, direction: direction))
        let container = UIViewController()
        container.loadViewIfNeeded()
        container.view.backgroundColor = .white
        container.addChild(host)
        host.view.frame = CGRect(x: 37, y: 83, width: 320, height: 640)
        host.view.backgroundColor = .clear
        // Nonzero origin and an actual UIKit host transform test the named
        // coordinate space; do NOT substitute adjusted(...) calls for a drag.
        if ProcessInfo.processInfo.environment["TP_EDGE_FLIP"] == "1" {
            host.view.transform = CGAffineTransform(rotationAngle: .pi)
        }
        container.view.addSubview(host.view)
        host.didMove(toParent: container)
        return container
    }

    final class Model: ObservableObject {
        let suite: UserDefaults
        @Published var store: TPSettingsStore
        @Published var failure = ""
        var tick = 0
        init() throws {
            let domain = "com.twinpane.test.edge-ui.\(UUID().uuidString)"
            guard let suite = UserDefaults(suiteName: domain) else { throw TPSettingsInputError.invalid("fixture suite") }
            self.suite = suite
            self.store = try Self.open(suite)
        }
        static func open(_ suite: UserDefaults) throws -> TPSettingsStore {
            let bridge = try TPOriginalPreferences(suite: suite, keyboardSuite: suite)
            return try TPSettingsStore(preferences: bridge.bootstrapWindowPreferences(displayMinimum: 320),
                applications: [], headerApplicationIDs: [], preferencesURL: nil,
                originalBridge: bridge, displayMinimum: 320)
        }
        func reopen() { do { store = try Self.open(suite) } catch { failure = String(describing: error) } }
        func republish() {
            tick += 1
            do { try store.apply(.setFilter("tick-\(tick)")) } catch { failure = String(describing: error) }
        }
    }

    struct Screen: View {
        @ObservedObject var model: Model
        let direction: Int
        private let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
        var body: some View {
            ZStack {
                ObservedEditor(store: model.store, direction: direction, failure: { model.failure = $0 })
                VStack {
                    Button("Reopen") { model.reopen() }.accessibilityIdentifier("tp.edge.fixture.reopen")
                    Text(model.failure).accessibilityIdentifier("tp.edge.fixture.failure")
                    Spacer()
                }.padding(.top, 200)
            }.onReceive(timer) { _ in model.republish() }
        }
    }

    struct ObservedEditor: View {
        @ObservedObject var store: TPSettingsStore
        let direction: Int
        let failure: (String) -> Void
        var body: some View {
            ZStack {
                GeometryReader { proxy in
                    TPEdgeRangeBar(regions: store.preferences.edgeRegions, side: .both,
                        canvas: proxy.size, direction: direction, widthRange: 8...64) { action in
                            do { try store.apply(action) } catch { failure(String(describing: error)) }
                        }
                }.coordinateSpace(name: "tp.edge.canvas")
                VStack {
                    Text(String(format: "%.6f", store.preferences.edgeRegions.leftPositionFraction))
                        .accessibilityIdentifier("tp.edge.fixture.left-center")
                    Text(String(format: "%.6f", store.preferences.edgeRegions.rightPositionFraction))
                        .accessibilityIdentifier("tp.edge.fixture.right-center")
                }
            }
        }
    }
}
