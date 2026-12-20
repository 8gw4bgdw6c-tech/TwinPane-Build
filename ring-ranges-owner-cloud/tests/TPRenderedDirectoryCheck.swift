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
/// A different PNG or a body callback alone is not evidence of a visible directory.
@MainActor
func checkAndCaptureRenderedSystemDirectory(window: UIWindow, store: TPSettingsStore,
                                            expectedRevision: UInt64, folder: URL) async throws {
    let began = ProcessInfo.processInfo.systemUptime
    var samples = 0
    var lastText: [String] = []
    let imagePath = folder.appendingPathComponent("owned-settings-directory.png")
    let observationPath = folder.appendingPathComponent("render-directory-observation.json")
    while ProcessInfo.processInfo.systemUptime - began < 12 {
        guard store.snapshot.page == .system, store.snapshot.revision == expectedRevision else {
            throw RingOwnedChecks.Failure.assertion("Directory Store changed before render: page=\(store.snapshot.page.rawValue) revision=\(store.snapshot.revision), expected \(expectedRevision)")
        }
        // Yield to the real display/update queue; success depends on visible content,
        // never on this interval alone. The deadline is bounded and is not extended.
        try await Task.sleep(nanoseconds: 100_000_000)
        window.layoutIfNeeded()
        var rendered = false
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            rendered = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        guard rendered, let pixels = image.cgImage, let png = image.pngData() else {
            throw RingOwnedChecks.Failure.assertion("Directory capture has no actual UIKit image")
        }
        try png.write(to: imagePath, options: .atomic)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US", "zh-Hans"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: pixels, options: [:]).perform([request])
        guard let observations = request.results else {
            throw RingOwnedChecks.Failure.assertion("Vision did not produce directory text observations")
        }
        lastText = try observations.map { observation in
            guard let candidate = observation.topCandidates(1).first else {
                throw RingOwnedChecks.Failure.assertion("A directory text observation had no candidate")
            }
            return candidate.string
        }
        let normalized = lastText.map { $0.filter { !$0.isWhitespace }.lowercased() }
        let joined = normalized.joined()
        let systemTitle = normalized.contains("系统")
        let calendarRow = joined.contains("fixturecalendar")
        let shortcutControl = joined.contains("加入应用盘")
        let filterControl = joined.contains("过滤")
        let wrongUserRow = joined.contains("fixturenotes")
        let oldGestureContent = joined.contains("浮窗手势区域")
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
        let accepted = systemTitle && calendarRow && shortcutControl && filterControl &&
            !wrongUserRow && !oldGestureContent && renderedStateMatches
        samples += 1
        let observation: [String: Any] = [
            "status": accepted ? "RENDERED_SYSTEM_DIRECTORY_PASS" : "RENDERED_SYSTEM_DIRECTORY_PENDING",
            "source": "actualUIKitPixelsVisionOCR", "storePage": store.snapshot.page.rawValue,
            "storeRevision": store.snapshot.revision, "expectedRevision": expectedRevision,
            "renderedStateMatches": renderedStateMatches, "attachedRenderSnapshots": snapshots,
            "sample": samples, "seconds": ProcessInfo.processInfo.systemUptime - began,
            "recognizedText": lastText, "systemTitle": systemTitle,
            "calendarRow": calendarRow, "shortcutControl": shortcutControl,
            "filterControl": filterControl, "wrongUserRow": wrongUserRow,
            "oldGestureContent": oldGestureContent]
        let data = try JSONSerialization.data(withJSONObject: observation, options: [.sortedKeys])
        try data.write(to: observationPath, options: .atomic)
        print("TWINPANE_RENDER_SAMPLE sample=\(samples) storePage=\(store.snapshot.page.rawValue) revision=\(store.snapshot.revision) system=\(systemTitle) calendar=\(calendarRow) shortcut=\(shortcutControl) filter=\(filterControl) staleGestures=\(oldGestureContent)")
        if accepted {
            print("TWINPANE_RENDERED_SYSTEM_DIRECTORY_PASS source=pixels calendar=true filter=true shortcut=true privateDirectory=false")
            return
        }
    }
    throw RingOwnedChecks.Failure.assertion("Visible system-directory content did not converge within 12 seconds; Store page=\(store.snapshot.page.rawValue) revision=\(store.snapshot.revision), OCR=\(lastText)")
}
