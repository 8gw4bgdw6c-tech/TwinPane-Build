import UIKit

// Standalone UI-test shell. Deliberately does not compile or call CloudMain:
// its state-test Task exits the app and would terminate a real XCUITest drag.
@main
@MainActor
final class TPTriggerFixtureAppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "TPTriggerFixture", sessionRole: session.role)
        configuration.delegateClass = TPTriggerFixtureSceneDelegate.self
        return configuration
    }
}

@MainActor
final class TPTriggerFixtureSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        do {
            let fixture = try TPCardGestureFixture.makeIfRequested() ?? TPTriggerEditorFixture.makeIfRequested()
            guard let fixture else {
                throw TPSettingsInputError.invalid("TP_EDGE_UI_FIXTURE=1 or TP_CARD_UI_FIXTURE=1 is required")
            }
            window.rootViewController = fixture
        } catch {
            let controller = UIViewController()
            let label = UILabel()
            label.text = "FIXTURE_SETUP_FAILED: \(error)"
            label.accessibilityIdentifier = "tp.edge.fixture.setup-failed"
            label.numberOfLines = 0
            controller.view = label
            window.rootViewController = controller
        }
        self.window = window
        window.makeKeyAndVisible()
    }
}
