import UIKit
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
        DispatchQueue.main.async {
            let result: [String: Any]
            let code: Int32
            do {
                let count = try RingOwnedChecks.run()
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
