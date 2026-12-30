import SwiftUI
import UIKit

/// Read-only test observation injected into the compiled COPY by run_simulator.py.
/// No product state setters, preference writes, identity resets or layout forcing.
@MainActor
struct TPSettingsVisualProbe: UIViewRepresentable {
    let themeIndex: Int
    func makeUIView(context: Context) -> TPSettingsVisualProbeView {
        TPSettingsVisualProbeView(themeIndex: themeIndex)
    }
    func updateUIView(_ view: TPSettingsVisualProbeView, context: Context) { view.themeIndex = themeIndex }
}

@MainActor
final class TPSettingsVisualProbeView: UIView {
    var themeIndex: Int
    init(themeIndex: Int) {
        self.themeIndex = themeIndex
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Test probe requires an explicit theme") }
}

@MainActor
enum TPSettingsVisualChecks {
    private static func descendants(_ root: UIView) -> [UIView] {
        var queue = [root], result: [UIView] = []
        while let view = queue.popLast() { result.append(view); queue.append(contentsOf: view.subviews) }
        return result
    }

    private static func theme(in controller: UIViewController) async throws -> Int {
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        while ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(nanoseconds: 30_000_000)
            let probes = descendants(controller.view).compactMap { $0 as? TPSettingsVisualProbeView }
                .filter { $0.window != nil }
            if probes.count == 1 { return probes[0].themeIndex }
        }
        throw RingOwnedChecks.Failure.assertion("No exact attached settings-theme observation")
    }

    private static func capture(_ window: UIWindow, name: String, folder: URL) throws {
        var rendered = false
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            rendered = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        guard rendered, let png = image.pngData(), png.count > 1000 else {
            throw RingOwnedChecks.Failure.assertion("Settings visual capture failed: " + name)
        }
        try png.write(to: folder.appendingPathComponent(name + ".png"), options: .atomic)
    }

    /// Actual UIKit hosting/capture checks. Does NOT certify runtime consumers,
    /// private launches, physical touch, keyboard behavior or screenshot parity.
    static func run(in window: UIWindow, folder: URL) async throws -> Int {
        var count = 0
        func check(_ condition: Bool, _ message: String) throws {
            guard condition else { throw RingOwnedChecks.Failure.assertion(message) }
            count += 1
        }
        let previous = window.rootViewController
        defer { window.rootViewController = previous }
        let preferences = try TPWindowPreferences(customRatioEnabled: true, ratioWeight: 17,
            customDampingEnabled: true, damping: 1.0, fourEdges: true)
        let app = TPSettingsApplication(image: UIImage(systemName: "app.fill"), title: "Fixture App",
            bundleID: "fixture.twinpane.settings-visual", isSystem: false, isCustom: false,
            isEnabled: false, connection: .connected)
        let store = try TPSettingsStore(preferences: preferences, applications: [app], headerApplicationIDs: [])
        store.isModifyingRing = true
        let first = store.makeViewController()
        window.rootViewController = first
        let originalTheme = try await theme(in: first)
        try capture(window, name: "settings-refined-home", folder: folder)
        for page in [TPSettingsPage.windows, .listening, .users, .system, .gestures] {
            _ = try store.apply(.selectPage(page))
            let currentTheme = try await theme(in: first)
            try check(currentTheme == originalTheme, "Page switch advanced the settings theme")
        }
        for value in [1.05, 1.10, 1.0] {
            _ = try store.apply(.setOption(id: TPSettingsCatalog.ID.damping.rawValue, value: .number(value)))
            let currentTheme = try await theme(in: first)
            try check(currentTheme == originalTheme, "Slider refresh advanced the settings theme")
        }
        store.isModifyingRing = false
        window.rootViewController = previous
        store.isModifyingRing = true
        let reopened = store.makeViewController()
        window.rootViewController = reopened
        let reopenedTheme = try await theme(in: reopened)
        try check(reopenedTheme != originalTheme, "Closing/reopening did not rotate the settings theme")
        try capture(window, name: "settings-refined-reopened", folder: folder)

        // These are explicit UI fixtures, not assertions that backend consumers work.
        for connected in [false, true] {
            let connection: TPSettingsConnection = connected ? .connected : .unconnected("fixture unavailable")
            var actions: [TPSettingsAction] = []
            let detail = TPSettingsApplicationDetail(application: app, preferences: preferences, scale: 1,
                onAction: { actions.append($0) }, onLaunch: nil, globalActivation: true,
                globalInterception: false, activationConnection: connection,
                interceptionConnection: connection, ratioConnection: connection)
            let content = VStack { detail; Spacer() }.padding(18)
                .background(TPSettingsPaint.background)
                .environment(\.tpSettingsTheme, TPSettingsTheme.palettes[0])
                .environment(\.accessibilityReduceMotion, true)
            let host = UIHostingController(rootView: content)
            window.rootViewController = host
            try await Task.sleep(nanoseconds: 200_000_000)
            let toggles = descendants(host.view).compactMap { $0 as? UISwitch }
            // If an SDK changes SwiftUI's native toggle representation, fail
            // explicitly rather than passing without observing the real controls.
            try check(toggles.count == 3, "Expected three actual native application toggles")
            try check(toggles.allSatisfy { $0.isEnabled == connected }, "Application capability gate is not reflected in UIKit")
            if connected {
                try check(toggles.filter { $0.isOn }.count == 2, "Per-app defaults did not inherit activation/ratio globals independently")
            } else {
                for toggle in toggles { toggle.sendActions(for: .valueChanged) }
                try check(actions.isEmpty, "Disabled application toggle dispatched an action")
            }
            try capture(window, name: connected ? "settings-application-connected" : "settings-application-unavailable", folder: folder)
        }
        let large = TPSettingsOptionRow(option: TPSettingsCatalog.option(.keyboardAvoidance,
            control: .information, connection: .unconnected("fixture unavailable")), scale: 1, onAction: { _ in })
            .environment(\.dynamicTypeSize, .accessibility3)
            .environment(\.accessibilityReduceMotion, true)
            .padding(18).background(TPSettingsPaint.background)
        window.rootViewController = UIHostingController(rootView: large)
        try await Task.sleep(nanoseconds: 200_000_000)
        try capture(window, name: "settings-accessibility-unavailable", folder: folder)
        count += 1
        print("TWINPANE_SETTINGS_VISUAL_PASS count=\(count) actualUIKit=true runtimeConsumers=false visualParity=false")
        return count
    }
}
