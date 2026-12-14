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
        DispatchQueue.main.async {
            let result: [String: Any]
            let code: Int32
            do {
                let count = try RingOwnedChecks.run()
                try renderMotionSamples()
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
        let renderer = ImageRenderer(content: card.modifier(projection))
        renderer.scale = 1
        guard let data = renderer.uiImage?.pngData() else {
            throw RingOwnedChecks.Failure.assertion("SwiftUI frame \(index) missing")
        }
        try data.write(to: folder.appendingPathComponent("motion-\(index).png"))
    }
    print("TWINPANE_SAMPLED_FRAMES count=\(fractions.count) kind=SwiftUI_fixture")
}
