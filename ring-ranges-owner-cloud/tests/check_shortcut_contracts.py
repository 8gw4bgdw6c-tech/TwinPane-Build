#!/usr/bin/env python3
"""Offline source/JSON-field contracts only. Does NOT compile or execute Swift."""
import hashlib
import json
import os
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STAGE = Path(os.environ.get("TP_TEST_STAGE", str(ROOT / "stage")))
PATHS = {
    "preferences": "source/TPWindowPreferences.swift",
    "models": "ui/TPSettingsModels.swift",
    "store": "ui/TPSettingsStore.swift",
    "components": "ui/TPSettingsComponents.swift",
    "root": "ui/TPSettingsRoot.swift",
    "entry": "source/TPRuntimeSettingsEntry.swift",
}
SOURCES = {key: (STAGE / value).read_text() for key, value in PATHS.items()}
NATIVE_HOOK = (STAGE / "native/TPRuntimeWindowHook.mm").read_text()
WINDOW_HOST = (STAGE / "source/TPRuntimeWindowHost.swift").read_text()
SCENE_HOST = (STAGE / "native/TPSceneHost.mm").read_text()
CARD_RENDERER = (STAGE / "source/TPCardRenderer.swift").read_text()
GESTURE_CONTRACT = (STAGE / "source/TPGestureContract.swift").read_text()
GESTURE_CONTRACT = (STAGE / "source/TPGestureContract.swift").read_text()
CARD_CONTROLLER = (STAGE / "source/TPCardViewController.swift").read_text()
STATE_LINK_SCRIPT = (STAGE / "compile-state-link-only.sh").read_text()
RUN_STATE_SCRIPT = (STAGE / "run-state-tests.sh").read_text()


def contracts(src):
    p, m, s, c, r, e = (src[k] for k in PATHS)
    failures = []

    def require(name, value):
        if not value:
            failures.append(name)

    require("default-empty", "var shortcutApplicationIDs: [String] = []" in p)
    require("strict-decode", "if values.contains(.shortcutApplicationIDs)" in p and
            "try values.decode([String].self, forKey: .shortcutApplicationIDs)" in p and
            "Set(shortcutApplicationIDs).count == shortcutApplicationIDs.count" in p and
            "shortcutApplicationIDs.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })" in p)
    require("launch-isolation", "result.shortcutApplicationIDs = []" in p)
    require("setting-retention", "next.shortcutApplicationIDs = shortcutApplicationIDs" in p)
    require("independent-action", "case setApplicationShortcut(bundleID: String, enabled: Bool)" in m)
    require("retired-gate", "case .setOption, .setRingParameter, .setApplicationRatio, .setApplicationShortcut:" in s)
    branch = s.split("case let .setApplicationShortcut(bundleID, enabled):", 1)[-1].split("case .setApplicationEnabled", 1)[0]
    require("directory-validation", "guard !bundleID.trimmingCharacters" in branch and
            "snapshot.applications.contains(where: { $0.bundleID == bundleID })" in branch)
    require("append-once", "if !next.shortcutApplicationIDs.contains(bundleID) { next.shortcutApplicationIDs.append(bundleID) }" in branch)
    require("ordered-removal", "next.shortcutApplicationIDs.removeAll { $0 == bundleID }" in branch)
    require("ratio-isolation", "tidyRatios = false" in branch and "if tidyRatios && next.tidyCustom" in s)
    require("edge-ratio-isolation", "if id == TPSettingsCatalog.ID.triggerEdge.rawValue { tidyRatios = false }" in s)
    noop = s.find("guard next != preferences || originalWrite != nil || ringWrite != nil || page != snapshot.page || filter != snapshot.filter else")
    candidate = s.find("let candidate = try Self.makeSnapshot")
    write = s.find("try JSONEncoder().encode(next).write(to: url, options: .atomic)")
    commit = s.find("state = State(preferences: next, snapshot: candidate)")
    require("transaction-order", 0 <= noop < candidate < write < commit)
    require("suite-write-not-short-circuited", "guard next != preferences || originalWrite != nil || ringWrite != nil || page != snapshot.page || filter != snapshot.filter else" in s)
    require("immutable-seed", "private let callerHeaderIDs: [String]" in s and
            s.count("headerApplicationIDs: callerHeaderIDs,") == 2 and
            "headerApplicationIDs: snapshot.headerApplicationIDs" not in s)
    require("caller-seed-validation", "guard Set(headerApplicationIDs).count == headerApplicationIDs.count" in s and
            "headerApplicationIDs.allSatisfy({ initialApplicationIDs.contains($0) })" in s)
    require("row-initializer-compatible", "ratioPreferences: TPWindowPreferences?, shortcutEnabled: Bool? = nil," in c)
    require("header-consumption", "(headerApplicationIDs + preferences.shortcutApplicationIDs).filter" in s and
            "availableIDs.contains($0) && seen.insert($0).inserted" in s)
    require("old-refusals", 'case .setApplicationEnabled, .openApplication:\n            throw TPSettingsInputError.invalid("应用激活开关和完整详情尚未接入")' in s)
    require("activation-not-connected", '? .unconnected("应用激活开关和完整详情尚未接入") : app.connection' in s)
    require("shortcut-toggle", "onAction(.setApplicationShortcut(bundleID: application.bundleID, enabled: $0))" in c and
            'Text("加入应用盘")' in c and "浮窗激活" not in c and "onAction(.setApplicationEnabled" not in c)
    require("root-binding", "shortcutEnabled: connectedStore.map { $0.preferences.shortcutApplicationIDs.contains(app.bundleID) }" in r)
    require("existing-launch-path", "orderedIDs: snapshot.headerApplicationIDs" in r and
            "onLaunchApplication: { launchApplication($0) }" in r and "try handler(bundleID)" in r and
            "if launchableApplicationIDs.contains(app.bundleID)" in c and "onLaunchApplication(app.bundleID)" in c)
    require("factory-empty-seed", "headerApplicationIDs: [], preferencesURL:" in e)
    require("honest-empty-prompt", "到用户或系统页，开启“加入应用盘”" in c and "尚无应用目录" not in c)
    actions = set(re.findall(r"^    case (\w+)", m.split("public enum TPSettingsAction", 1)[1].split("public struct TPSettingsSnapshot", 1)[0], re.M))
    cases = set(re.findall(r"\.(\w+)", s.split("switch action {", 2)[2].split("// Use the whole", 1)[0]))
    require("action-switch-coverage", actions <= cases)
    return failures


assert not contracts(SOURCES), contracts(SOURCES)
assert 'SBFluidSwitcherScreenEdgePanGestureRecognizer' in NATIVE_HOOK
assert 'observeOriginalPullAdmission' in NATIVE_HOOK and 'previousTongueAdmit' in NATIVE_HOOK
assert 'touch.phase == UITouchPhaseBegan && allowed' in NATIVE_HOOK
assert 'observeScreenEdgePan<Down>' in NATIVE_HOOK and 'observeScreenEdgePan<Move>' in NATIVE_HOOK
assert 'observeScreenEdgePan<Up>' in NATIVE_HOOK and 'observeScreenEdgeReset' in NATIVE_HOOK
assert 'static bool emitPanOnce' in NATIVE_HOOK and 'lastTouchTimestamp == timestamp' in NATIVE_HOOK
assert 'E == Admit && [recognizer isKindOfClass:UIPanGestureRecognizer.class]' in NATIVE_HOOK
assert 'emitPanOnce(Admit, (UIPanGestureRecognizer *)recognizer, touch)' in NATIVE_HOOK
assert 'const BOOL allowed = ((Original)previousTongueAdmit)(target, selector, recognizer, touch)' in NATIVE_HOOK
assert 'return allowed;' in NATIVE_HOOK
assert 'input.handleRects.contains(where: { $0.contains(point) }) { return false }' in WINDOW_HOST
# Original ordinary content: exact Scene clientSettings.layers -> contextID
# filter -> _UIContextLayerHostView(same layer pointer) -> same host UIView array.
assert 'clientSettings' in SCENE_HOST and 'layers' in SCENE_HOST
assert 'homeSwipe(location:drag.location,' in CARD_RENDERER
assert 'predictedEnd:drag.predictedEndLocation' in CARD_RENDERER
assert 'homeSwipe(from:' not in CARD_RENDERER + GESTURE_CONTRACT
assert 'static func acceptsLeftCornerResetTapCount(_ count: Int) -> Bool { count == 2 }' in GESTURE_CONTRACT
assert 'acceptsLeftCornerResetTapCount(model.configuration.minimizeTapCount)' in CARD_RENDERER
assert 'homeSwipe(location:drag.location,' in CARD_RENDERER
assert 'predictedEnd:drag.predictedEndLocation' in CARD_RENDERER
assert 'homeSwipe(from:' not in CARD_RENDERER + GESTURE_CONTRACT
assert 'static func homeSwipe(location: CGPoint, predictedEnd: CGPoint)' in GESTURE_CONTRACT
assert 'Class layerHostClass = NSClassFromString(@"_UIContextLayerHostView")' in SCENE_HOST
assert 'isKeyboardLayer' in SCENE_HOST
assert 'if ([(id<TPOriginalSceneLayerAPI>)layer isKeyboardLayer]) continue;' in SCENE_HOST
assert 'contextID == 0' in SCENE_HOST
assert all(name in STATE_LINK_SCRIPT for name in ('TPCardContentChecks.swift', 'TPPresentationCaptureChecks.swift', 'TPHomeTapChecks.swift', 'TPHapticChecks.swift', 'TPMiniChecks.swift', 'TPEdgeLongPressChecks.swift', 'TPSceneTrimChecks.swift', 'TPSettingsBackendChecks.swift', 'RingOwnedChecks.swift'))
assert all(name in RUN_STATE_SCRIPT for name in ('TPCardContentChecks.swift', 'TPPresentationCaptureChecks.swift', 'TPHomeTapChecks.swift', 'TPHapticChecks.swift', 'TPMiniChecks.swift', 'TPEdgeLongPressChecks.swift', 'TPSceneTrimChecks.swift', 'TPSettingsBackendChecks.swift', 'RingOwnedChecks.swift'))
assert 'TWINPANE_STATE_COMPILE_LINK_ONLY_COMPLETE' in STATE_LINK_SCRIPT
assert './build/state-tests/RingOwnedChecks' not in STATE_LINK_SCRIPT
assert 'env -u DYLD_' not in STATE_LINK_SCRIPT

assert 'if (index == 0)' in SCENE_HOST and 'BOOL resize = YES;' in SCENE_HOST
assert 'index++' in SCENE_HOST
assert 'sameLayers' in SCENE_HOST and 'sourceLayers[i] != _originalSourceLayers[i]' in SCENE_HOST
assert 'sampleOriginalLayersForScene:scene error:' in SCENE_HOST
assert 'originalContentViewsHandler' in SCENE_HOST
assert 'sceneHost?.view === view || content.owns(view)' in CARD_CONTROLLER
assert 'content.isMounted(in: root)' in CARD_CONTROLLER
assert 'for (UIView *layerView in _originalContentViews) [layerView removeFromSuperview]' in SCENE_HOST
assert '.background(Color.black' not in CARD_RENDERER
assert '.background(Color.clear.allowsHitTesting(false))' in CARD_RENDERER
print('ORIGINAL_LAYER_CONTENT_SOURCE_CONTRACT_PASS exactScene=true layerContextFilter=true originalUIView=true updates=true teardown=true blackFallback=false')
mutations = [
    ("preferences", "var shortcutApplicationIDs: [String] = []", "var shortcutApplicationIDs: [String] = [\"forced\"]", "default-empty"),
    ("preferences", "try values.decode([String].self, forKey: .shortcutApplicationIDs)", "try values.decodeIfPresent([String].self, forKey: .shortcutApplicationIDs) ?? []", "strict-decode"),
    ("preferences", "result.shortcutApplicationIDs = []", "", "launch-isolation"),
    ("preferences", "next.shortcutApplicationIDs = shortcutApplicationIDs", "", "setting-retention"),
    ("store", "case .setOption, .setRingParameter, .setApplicationRatio, .setApplicationShortcut:", "case .setOption, .setApplicationRatio:", "retired-gate"),
    ("store", "guard !bundleID.trimmingCharacters", "if !bundleID.trimmingCharacters", "directory-validation"),
    ("store", "if !next.shortcutApplicationIDs.contains(bundleID)", "if true", "append-once"),
    ("store", "next.shortcutApplicationIDs.removeAll { $0 == bundleID }", "", "ordered-removal"),
    ("store", "tidyRatios = false\n        case .setApplicationEnabled", "tidyRatios = true\n        case .setApplicationEnabled", "ratio-isolation"),
    ("store", "if id == TPSettingsCatalog.ID.triggerEdge.rawValue { tidyRatios = false }", "", "edge-ratio-isolation"),
    ("store", "guard next != preferences || originalWrite != nil || ringWrite != nil || page != snapshot.page || filter != snapshot.filter else", "guard true else", "suite-write-not-short-circuited"),
    ("store", "try JSONEncoder().encode(next).write(to: url, options: .atomic)", "", "transaction-order"),
    ("store", "headerApplicationIDs: callerHeaderIDs,", "headerApplicationIDs: snapshot.headerApplicationIDs,", "immutable-seed"),
    ("store", "(headerApplicationIDs + preferences.shortcutApplicationIDs).filter", "headerApplicationIDs.filter", "header-consumption"),
    ("store", "availableIDs.contains($0) && seen.insert($0).inserted", "seen.insert($0).inserted", "header-consumption"),
    ("store", "case .setApplicationEnabled, .openApplication:", "case .openApplication:", "old-refusals"),
    ("store", '? .unconnected("应用激活开关和完整详情尚未接入") : app.connection', '? .connected : app.connection', "activation-not-connected"),
    ("components", "onAction(.setApplicationShortcut(bundleID:", "onAction(.setApplicationEnabled(bundleID:", "shortcut-toggle"),
    ("root", "onLaunchApplication: { launchApplication($0) }", "onLaunchApplication: { _ in }", "existing-launch-path"),
    ("store", "guard Set(headerApplicationIDs).count == headerApplicationIDs.count", "guard true", "caller-seed-validation"),
    ("components", "ratioPreferences: TPWindowPreferences?, shortcutEnabled: Bool? = nil,", "ratioPreferences: TPWindowPreferences?, shortcutEnabled: Bool?,", "row-initializer-compatible"),
]
for key, old, new, expected in mutations:
    assert old in SOURCES[key], (key, old)
    changed = dict(SOURCES)
    changed[key] = changed[key].replace(old, new, 1)
    assert expected in contracts(changed), ("negative control escaped", expected)
print(f"SOURCE_CONTRACT_PASS mutation_negative_controls={len(mutations)} swiftExecuted=false")

# Narrow JSON-field schema contract, NOT a Python model of Store/decoder behavior.
# Swift decoding and Codable synthesis are checked only by TPApplicationShortcutChecks on Apple.
SHORTCUT_FIELD_SCHEMA = {
    "type": "array", "items": {"type": "string", "minLength": 1, "pattern": r"\S"},
    "uniqueItems": True,
}


def field_schema_accepts(document):
    if "shortcutApplicationIDs" not in document:
        return True
    value = document["shortcutApplicationIDs"]
    item_schema = SHORTCUT_FIELD_SCHEMA["items"]
    return (type(value) is list and all(type(item) is str and len(item) >= item_schema["minLength"] and
            re.search(item_schema["pattern"], item) for item in value) and
            (not SHORTCUT_FIELD_SCHEMA["uniqueItems"] or len(set(value)) == len(value)))


valid = [{}, {"shortcutApplicationIDs": []}, {"shortcutApplicationIDs": ["test.b", "test.a"]}]
invalid = [None, ["test.a", "test.a"], [""], [" \n"], [1], "test.a", ["test.a", None], {"id": "test.a"}]
for fixture in valid:
    assert field_schema_accepts(json.loads(json.dumps(fixture)))
for fixture in invalid:
    assert not field_schema_accepts(json.loads(json.dumps({"shortcutApplicationIDs": fixture}))), fixture
print(f"JSON_FIELD_SCHEMA_CONTRACT_PASS valid={len(valid)} invalid={len(invalid)} swiftExecuted=false")

baseline = json.loads((ROOT / "CLOUD57_BASELINE_SHA256.json").read_text())
changed = []
for relative, expected in baseline.items():
    path = STAGE / relative
    assert path.is_file(), ("baseline file missing", relative)
    actual = hashlib.sha256(path.read_bytes()).hexdigest()
    if actual != expected:
        changed.append(relative)
expected_changed = set(PATHS.values()) | {
    "build-native.sh", "run-state-tests.sh",
    "ui/TPSettingsComponents.swift", "native/TPSceneHost.h", "native/TPSceneHost.mm",
    "native/TPActiveSceneSelection.h", "native/TPSceneHost.h", "native/TPSceneHost.mm", "native/TPRuntimeActiveSceneBootstrap.mm", "native/TPRuntimeApplications.mm", "source/TPRuntimeWindowHost.swift",
    "native/TPRuntimeSettingsEntry.mm", "preferences/TPPreferencesController.m", "source/TwinPane-Bridging-Header.h",
    "ui/TPSettingsCatalog.swift", "ui/TPConnectedSettings.swift", "ui/TPSettingsModels.swift", "ui/TPSettingsStore.swift", "ui/TPSettingsRoot.swift", "ui/TPSettingsOptionRow.swift", "ui/TPSettingsDock.swift",
    "source/TPCardRenderer.swift", "source/TPWindowConfiguration.swift", "source/TPWindowModel.swift", "source/TPEdgeActivationRegions.swift",
    "source/TPRingSelectionOwner.swift", "source/TPRingWindowItem.swift", "source/TPRuntimeFirstLaunch.swift",
    "source/TPSystemRingInput.swift", "native/TPRuntimeWindowHook.mm", "source/TwinPaneOwnedRingIcons.swift", "source/TwinPaneOwnedRingView.swift",
    "source/TwinPaneRingState.swift", "source/TwinPaneRingWindowIcons.swift"}
expected_changed |= {
    "source/TwinPaneRingItemLayout.swift", "source/TwinPanePinnedSelection.swift", "source/TwinPaneRingTripleTap.swift",
    "source/TPGeometry.c", "source/TPGeometry.h", "source/TPNativeCanvasView.swift",
    "source/TPRuntimeLaunchConfiguration.swift", "source/TPRuntimeRingController.swift",
    "source/TPRuntimeRingRootView.swift", "source/TPGestureContract.swift",
    "source/TPCardViewController.swift", "source/TPWindowStackController.swift",
    "source/TPCardContent.swift", "ui/Tests/RingOwnedChecks.swift", "ui/Tests/TPSettingsBackendChecks.swift", "ui/Tests/TPSettingsModelMain.swift", "ui/Tests/TPCardContentChecks.swift"}
assert set(changed) == expected_changed, ("unexpected production change", changed)
for relative in changed:
    print("CHANGED_SHA256", relative, hashlib.sha256((STAGE / relative).read_bytes()).hexdigest())
print(f"BASELINE_SCOPE_PASS total={len(baseline)} changed={len(changed)} unchanged={len(baseline)-len(changed)} runtimeEntryDiagnosed=true")
swift_tests = (ROOT / "tests/TPApplicationShortcutChecks.swift").read_text()
for token in ["TPRuntimeSettingsEntry.makeHostStore", "store.apply(.setApplicationShortcut", "JSONDecoder().decode(TPWindowPreferences.self",
              "store.$state.dropFirst().sink", "blocked.$state.dropFirst().sink", "store.preferences.forLaunch", ".setApplicationEnabled(bundleID:"]:
    assert token in swift_tests, ("production Swift test missing", token)
print("APPLE_SWIFT_TEST_SOURCE_PRESENT execution=NOT_RUN build=NOT_RUN privateLaunch=NOT_TESTED")
