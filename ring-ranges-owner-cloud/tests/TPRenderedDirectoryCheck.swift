import UIKit
import SwiftUI
import Vision
import Foundation

/// Test-only transparent observation attached to the generated SwiftUI copy.
/// It does not set accepted state, reset identity, trigger actions or replace views.
@MainActor
struct TPSettingsRenderObservationView: UIViewRepresentable {
    let incomingPage: String
    let incomingRevision: UInt64
    let acceptedPage: String
    let acceptedRevision: UInt64

    func makeUIView(context: Context) -> TPSettingsRenderProbeView {
        TPSettingsRenderProbeView(incomingPage: incomingPage, incomingRevision: incomingRevision,
            acceptedPage: acceptedPage, acceptedRevision: acceptedRevision)
    }

    func updateUIView(_ view: TPSettingsRenderProbeView, context: Context) {
        view.incomingPage = incomingPage
        view.incomingRevision = incomingRevision
        view.acceptedPage = acceptedPage
        view.acceptedRevision = acceptedRevision
    }
}

@MainActor
final class TPSettingsRenderProbeView: UIView {
    var incomingPage: String
    var incomingRevision: UInt64
    var acceptedPage: String
    var acceptedRevision: UInt64

    init(incomingPage: String, incomingRevision: UInt64,
         acceptedPage: String, acceptedRevision: UInt64) {
        self.incomingPage = incomingPage
        self.incomingRevision = incomingRevision
        self.acceptedPage = acceptedPage
        self.acceptedRevision = acceptedRevision
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use explicit test render snapshot") }
}

/// Cloud-test-only pixel observation. No product state is modified here.
/// The historical "acceptedPage" probe label denotes the snapshot actually read
/// by the View; connected rendering no longer reads its standalone @State copy.
@MainActor
func checkAndCaptureRenderedSystemDirectory(window: UIWindow, store: TPSettingsStore,
                                            expectedRevision: UInt64, folder: URL) async throws {
    let began = ProcessInfo.processInfo.systemUptime
    var samples = 0
    let imagePath = folder.appendingPathComponent("owned-settings-directory.png")
    let observationPath = folder.appendingPathComponent("render-directory-observation.json")
    while ProcessInfo.processInfo.systemUptime - began < 12 {
        guard store.snapshot.page == .system, store.snapshot.revision == expectedRevision else {
            throw RingOwnedChecks.Failure.assertion("Directory Store changed before render")
        }
        // Yield between state observations. OCR is not performed until the exact
        // visible-window input/display state agrees, and never blocks this actor.
        try await Task.sleep(nanoseconds: 100_000_000)
        window.layoutIfNeeded()
        var queue: [UIView] = [window]
        var probes: [TPSettingsRenderProbeView] = []
        while let view = queue.popLast() {
            if let probe = view as? TPSettingsRenderProbeView, probe.window === window {
                probes.append(probe)
            }
            queue.append(contentsOf: view.subviews)
        }
        let snapshots: [[String: Any]] = probes.map { probe in
            ["incomingPage": probe.incomingPage, "incomingRevision": probe.incomingRevision,
             "acceptedPage": probe.acceptedPage, "acceptedRevision": probe.acceptedRevision,
             "attachedToExactWindow": probe.window === window]
        }
        let renderedStateMatches = probes.count == 1 && probes[0].incomingPage == "system" &&
            probes[0].acceptedPage == "system" && probes[0].incomingRevision == expectedRevision &&
            probes[0].acceptedRevision == expectedRevision
        var rendered = false
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            rendered = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        guard rendered, let png = image.pngData() else {
            throw RingOwnedChecks.Failure.assertion("Directory capture has no actual UIKit image")
        }
        try png.write(to: imagePath, options: .atomic)
        samples += 1
        var observation: [String: Any] = [
            "status": "RENDERED_SYSTEM_DIRECTORY_PENDING", "source": "actualUIKitPixelsVisionOCR",
            "storePage": store.snapshot.page.rawValue, "storeRevision": store.snapshot.revision,
            "expectedRevision": expectedRevision, "renderedStateMatches": renderedStateMatches,
            "attachedRenderSnapshots": snapshots, "sample": samples,
            "stateObservationSeconds": ProcessInfo.processInfo.systemUptime - began,
            "ocrExecuted": false]
        try JSONSerialization.data(withJSONObject: observation, options: [.sortedKeys])
            .write(to: observationPath, options: .atomic)
        print("TWINPANE_RENDER_STATE sample=\(samples) revision=\(store.snapshot.revision) exactDisplay=\(renderedStateMatches)")
        if !renderedStateMatches { continue }

        let ocrBegan = ProcessInfo.processInfo.systemUptime
        // Send encoded, immutable pixels to a non-main task. No UIKit object or
        // Scene/Store reference crosses this boundary. OCR duration is separate
        // from the 12-second state-observation budget and is reported honestly.
        let recognizedText = try await Task.detached(priority: .userInitiated) { () throws -> [String] in
            guard !Thread.isMainThread else {
                throw NSError(domain: "com.twinpane.cloud.render", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Vision must not block the main actor"])
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US", "zh-Hans"]
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(data: png, options: [:]).perform([request])
            guard let observations = request.results else {
                throw NSError(domain: "com.twinpane.cloud.render", code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Vision returned no text observations"])
            }
            return try observations.map { observation in
                guard let candidate = observation.topCandidates(1).first else {
                    throw NSError(domain: "com.twinpane.cloud.render", code: 3,
                        userInfo: [NSLocalizedDescriptionKey: "Vision observation has no text candidate"])
                }
                return candidate.string
            }
        }.value
        guard store.snapshot.page == .system, store.snapshot.revision == expectedRevision,
              probes.count == 1, probes[0].window === window,
              probes[0].incomingPage == "system", probes[0].incomingRevision == expectedRevision,
              probes[0].acceptedPage == "system", probes[0].acceptedRevision == expectedRevision else {
            throw RingOwnedChecks.Failure.assertion("Visible directory changed while pixels were being recognized")
        }
        let normalized = recognizedText.map { $0.filter { !$0.isWhitespace }.lowercased() }
        let joined = normalized.joined()
        let systemTitle = normalized.contains("系统")
        let calendarRow = joined.contains("fixturecalendar")
        let shortcutControl = joined.contains("加入应用盘")
        let filterControl = joined.contains("过滤")
        let wrongUserRow = joined.contains("fixturenotes")
        let oldGestureContent = joined.contains("浮窗手势区域")
        let accepted = systemTitle && calendarRow && shortcutControl && filterControl &&
            !wrongUserRow && !oldGestureContent && renderedStateMatches
        observation["status"] = accepted ? "RENDERED_SYSTEM_DIRECTORY_PASS" : "RENDERED_SYSTEM_DIRECTORY_PIXEL_FAILED"
        observation["recognizedText"] = recognizedText
        observation["systemTitle"] = systemTitle
        observation["calendarRow"] = calendarRow
        observation["shortcutControl"] = shortcutControl
        observation["filterControl"] = filterControl
        observation["wrongUserRow"] = wrongUserRow
        observation["oldGestureContent"] = oldGestureContent
        observation["ocrExecuted"] = true
        observation["ocrMainThread"] = false
        observation["ocrSeconds"] = ProcessInfo.processInfo.systemUptime - ocrBegan
        try JSONSerialization.data(withJSONObject: observation, options: [.sortedKeys])
            .write(to: observationPath, options: .atomic)
        guard accepted else {
            throw RingOwnedChecks.Failure.assertion("Displayed directory pixel semantics failed: \(recognizedText)")
        }
        print("TWINPANE_RENDERED_SYSTEM_DIRECTORY_PASS source=pixels calendar=true filter=true shortcut=true privateDirectory=false")
        return
    }
    throw RingOwnedChecks.Failure.assertion("Visible input/display state did not converge in the 12-second observation budget; see render-directory-observation.json")
}
