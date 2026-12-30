import Foundation
import Combine

/// Compile in the SAME module as production sources. No mocks, private launches or device catalog calls.
/// Invoke `try TPApplicationShortcutChecks.run()` on the main actor in an authorized Apple harness.
/// Or define TP_APPLICATION_SHORTCUT_CHECKS_MAIN, include this file instead of RingOwnedChecks.swift,
/// and reuse the production/native source list and SDK flags; do not change the legacy assertion total.
public enum TPApplicationShortcutChecks {
    private enum Failure: Error { case assertion(String) }

    @MainActor @discardableResult
    public static func run() throws -> Int {
        var count = 0
        func check(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
            guard try value() else { throw Failure.assertion(message) }
            count += 1
        }
        func rejects(_ message: String, _ operation: () throws -> Void) throws {
            var rejected = false
            do { try operation() } catch { rejected = true }
            try check(rejected, message)
        }
        let fm = FileManager.default
        // Fixtures are intentionally retained: no deletion, signing, native launch or network operations.
        let root = fm.temporaryDirectory.appendingPathComponent("TwinPaneShortcuts-\(UUID().uuidString)")
        let file = root.appendingPathComponent("TwinPane/preferences.json")
        let a = "test.shortcut.a", b = "test.shortcut.b", missing = "test.shortcut.missing"
        var orientations: [String: Int] = [:]
        let apps = try TPRuntimeSettingsEntry.settingsApplications([
            ["bundleIdentifier": a, "displayName": "A", "isSystem": false, "launchOrientation": 1],
            ["bundleIdentifier": b, "displayName": "B", "isSystem": true, "launchOrientation": 3]
        ], launchOrientations: &orientations)
        let store = try TPRuntimeSettingsEntry.makeHostStore(applicationSupport: root)
        try store.refreshRuntimeApplications(apps)
        try check(store.preferences.shortcutApplicationIDs.isEmpty && store.snapshot.headerApplicationIDs.isEmpty,
                  "Factory must not force installed apps into the header")
        var emissions = 0
        var diskBeforePublish = true
        let observation = store.$state.dropFirst().sink { candidate in
            emissions += 1
            if let bytes = try? Data(contentsOf: file),
               let disk = try? JSONDecoder().decode(TPWindowPreferences.self, from: bytes) {
                diskBeforePublish = diskBeforePublish && disk == candidate.preferences
            } else { diskBeforePublish = false }
        }
        defer { observation.cancel() }
        try store.apply(.setApplicationShortcut(bundleID: b, enabled: true))
        try store.apply(.setApplicationShortcut(bundleID: a, enabled: true))
        try check(store.preferences.shortcutApplicationIDs == [b, a] && store.snapshot.headerApplicationIDs == [b, a],
                  "Two application selection order was lost")
        try check(emissions == 2 && diskBeforePublish, "Persist before publishing the candidate")
        var revision = store.snapshot.revision
        var saved = try Data(contentsOf: file)
        try store.apply(.setApplicationShortcut(bundleID: b, enabled: true))
        try check(store.snapshot.revision == revision && emissions == 2 && (try Data(contentsOf: file)) == saved,
                  "Duplicate selection must be a no-op without publication or write")
        for action in [TPSettingsAction.setApplicationShortcut(bundleID: missing, enabled: true),
                       .setApplicationShortcut(bundleID: missing, enabled: false),
                       .setApplicationShortcut(bundleID: "", enabled: true),
                       .setApplicationEnabled(bundleID: missing, enabled: true), .openApplication(bundleID: a)] {
            try rejects("Unknown/unsupported action accepted") { try store.apply(action) }
        }
        try check(store.snapshot.revision == revision && emissions == 2 && (try Data(contentsOf: file)) == saved,
                  "Rejected action changed disk or published")
        try store.apply(.setApplicationShortcut(bundleID: b, enabled: false))
        try check(store.preferences.shortcutApplicationIDs == [a] && store.snapshot.headerApplicationIDs == [a],
                  "Cancellation retained the previous derived header")
        try store.apply(.setApplicationShortcut(bundleID: b, enabled: true))
        try check(store.preferences.shortcutApplicationIDs == [a, b], "Re-added choice must append exactly once")
        let launch = store.preferences.forLaunch(of: a)
        try store.apply(.setApplicationShortcut(bundleID: b, enabled: false))
        try check(store.preferences.forLaunch(of: a) == launch && launch.shortcutApplicationIDs.isEmpty,
                  "Unrelated shortcut selection invalidated pending launch preferences")
        try store.apply(.setApplicationShortcut(bundleID: b, enabled: true))
        for action in [TPSettingsAction.selectPage(.users), .setFilter("A"), .selectPage(.system), .setFilter("no-match")] {
            try store.apply(action)
            try check(store.preferences.shortcutApplicationIDs == [a, b] && store.snapshot.headerApplicationIDs == [a, b],
                      "Page or search filtering dropped global shortcut choices")
        }
        saved = try Data(contentsOf: file)
        try store.refreshRuntimeApplications([apps[1]])
        try check(store.preferences.shortcutApplicationIDs == [a, b] && store.snapshot.headerApplicationIDs == [b],
                  "Missing app must be retained in preferences but excluded from the header")
        try rejects("Missing app cancellation bypassed directory validation") {
            try store.apply(.setApplicationShortcut(bundleID: a, enabled: false))
        }
        try store.refreshRuntimeApplications(apps.reversed().map { $0 })
        try check(store.snapshot.headerApplicationIDs == [a, b] && (try Data(contentsOf: file)) == saved,
                  "Returning app did not recover its selection order, or refresh wrote preferences")
        try check(store.snapshot.applications.allSatisfy { !$0.connection.isConnected && !$0.isEnabled },
                  "Shortcut selection falsely connected the activation gate")
        for action in [TPSettingsAction.setOption(id: "fourEdges", value: .flag(true)),
                       .setOption(id: "windowRatio", value: .number(17)),
                       .setOption(id: "carrierShape", value: .choice("half")),
                       .setOption(id: "ringAutoPin", value: .flag(true)),
                       .setApplicationRatio(bundleID: a, mode: .custom)] {
            try store.apply(action)
            try check(store.preferences.shortcutApplicationIDs == [a, b], "Existing setting erased shortcuts")
        }
        saved = try Data(contentsOf: file)
        revision = store.snapshot.revision
        let restored = try TPRuntimeSettingsEntry.makeHostStore(applicationSupport: root)
        try check(restored.preferences == store.preferences && restored.snapshot.headerApplicationIDs.isEmpty,
                  "Factory failed to reopen JSON, or launched beyond its initially empty directory")
        try restored.refreshRuntimeApplications(apps)
        try check(restored.snapshot.headerApplicationIDs == [a, b], "Refreshed factory failed to consume persisted shortcuts")
        let priorEmissions = emissions
        try rejects("Retired host accepted shortcut writes") {
            try store.apply(.setApplicationShortcut(bundleID: a, enabled: false))
        }
        try check(store.snapshot.revision == revision && emissions == priorEmissions && (try Data(contentsOf: file)) == saved,
                  "Retired writer changed state or disk")
        for invalidSeed in [[b, b], [missing]] {
            try rejects("Caller header contract accepted duplicates or missing application") {
                _ = try TPSettingsStore(preferences: restored.preferences, applications: apps,
                                        headerApplicationIDs: invalidSeed)
            }
        }
        let seed = try TPSettingsStore(preferences: restored.preferences, applications: apps,
                                      headerApplicationIDs: [b])
        try check(seed.snapshot.headerApplicationIDs == [b, a], "Caller seed and shortcuts must merge in order without duplicates")
        try seed.apply(.setApplicationShortcut(bundleID: a, enabled: false))
        try check(seed.snapshot.headerApplicationIDs == [b], "Derived header was recycled as a seed on cancellation")
        try seed.refreshRuntimeApplications([])
        try seed.refreshRuntimeApplications(apps)
        try check(seed.snapshot.headerApplicationIDs == [b], "Caller fixture seed must survive directory refresh")
        // A shortcut-only edit must not tidy unrelated per-app ratio state or reset any global field.
        var independent = try restored.preferences.setting("tidyCustom", to: .flag(true))
        independent.applicationRatios[a] = .native
        independent.shortcutApplicationIDs = []
        let independentStore = try TPSettingsStore(preferences: independent, applications: apps, headerApplicationIDs: [])
        try independentStore.apply(.setApplicationShortcut(bundleID: b, enabled: true))
        var expected = independent
        expected.shortcutApplicationIDs = [b]
        try check(independentStore.preferences == expected, "Shortcut edit changed unrelated preferences")

        guard var json = try JSONSerialization.jsonObject(with: saved) as? [String: Any] else {
            throw Failure.assertion("Missing production JSON object")
        }
        json.removeValue(forKey: "shortcutApplicationIDs")
        let legacyBytes = try JSONSerialization.data(withJSONObject: json)
        let legacy = try JSONDecoder().decode(TPWindowPreferences.self, from: legacyBytes)
        try check(legacy.shortcutApplicationIDs.isEmpty, "Old JSON must default to no choices")
        try legacyBytes.write(to: file, options: .atomic)
        let legacyHost = try TPRuntimeSettingsEntry.makeHostStore(applicationSupport: root)
        try legacyHost.refreshRuntimeApplications(apps)
        try check(legacyHost.preferences == legacy && legacyHost.snapshot.headerApplicationIDs.isEmpty,
                  "Real factory did not migrate missing shortcut field to an empty header")
        let legacyRevision = legacyHost.snapshot.revision
        let invalid: [Any] = [NSNull(), [a, a], [""], [" \n"], [1], a, [a, NSNull()] as [Any], ["id": a]]
        for value in invalid {
            json["shortcutApplicationIDs"] = value
            let bytes = try JSONSerialization.data(withJSONObject: json)
            try rejects("Decoder accepted malformed shortcut field") {
                _ = try JSONDecoder().decode(TPWindowPreferences.self, from: bytes)
            }
            try bytes.write(to: file, options: .atomic)
            try rejects("Factory silently repaired malformed shortcut field") {
                _ = try TPRuntimeSettingsEntry.makeHostStore(applicationSupport: root)
            }
            try check(legacyHost.snapshot.revision == legacyRevision && legacyHost.preferences == legacy,
                      "Failed factory replaced the accepted host state")
        }
        // A directory at the destination deterministically denies atomic file writes without permissions changes/deletion.
        let blockedRoot = fm.temporaryDirectory.appendingPathComponent("TwinPaneShortcutBlocked-\(UUID().uuidString)")
        let blocked = try TPRuntimeSettingsEntry.makeHostStore(applicationSupport: blockedRoot)
        try blocked.refreshRuntimeApplications(apps)
        let blockedFile = blockedRoot.appendingPathComponent("TwinPane/preferences.json")
        try fm.createDirectory(at: blockedFile, withIntermediateDirectories: false)
        let before = blocked.state
        var blockedEmissions = 0
        let blockedObservation = blocked.$state.dropFirst().sink { _ in blockedEmissions += 1 }
        defer { blockedObservation.cancel() }
        try blocked.apply(.setApplicationShortcut(bundleID: b, enabled: false))
        try check(blockedEmissions == 0 && blocked.snapshot.revision == before.snapshot.revision,
                  "No-op attempted persistence or publication at a blocked path")
        try rejects("Shortcut write succeeded at a directory destination") {
            try blocked.apply(.setApplicationShortcut(bundleID: b, enabled: true))
        }
        try check(blocked.preferences == before.preferences && blocked.snapshot.revision == before.snapshot.revision &&
                  blocked.snapshot.headerApplicationIDs == before.snapshot.headerApplicationIDs && blockedEmissions == 0,
                  "Write failure changed accepted state or published")
        var isDirectory: ObjCBool = false
        try check(fm.fileExists(atPath: blockedFile.path, isDirectory: &isDirectory) && isDirectory.boolValue,
                  "Write failure damaged the blocker fixture")
        print("TWINPANE_APPLICATION_SHORTCUT_CHECKS_PASS count=\(count) realSwift=true privateLaunch=false")
        return count
    }
}

#if TP_APPLICATION_SHORTCUT_CHECKS_MAIN
@main
private enum TPApplicationShortcutChecksMain {
    @MainActor static func main() throws {
        try TPApplicationShortcutChecks.run()
    }
}
#endif
