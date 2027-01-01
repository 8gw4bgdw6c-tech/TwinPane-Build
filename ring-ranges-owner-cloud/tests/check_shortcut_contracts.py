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
EDGE_EDITOR = (STAGE / "ui/TPSettingsRoot.swift").read_text()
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
    require("retired-gate", "case .setOption, .setRingParameter, .setApplicationRatio, .setApplicationEnabled,\n                 .setApplicationInterception, .setApplicationShortcut, .swapApplicationShortcuts:" in s)
    branch = s.split("case let .setApplicationShortcut(bundleID, enabled):", 1)[-1].split("case let .setApplicationEnabled", 1)[0]
    require("directory-validation", "guard TPWindowPreferences.validShortcutID(bundleID)" in branch and
            "snapshot.applications.contains(where: { $0.bundleID == bundleID })" in branch)
    require("append-once", "if !next.shortcutApplicationIDs.contains(bundleID) { next.shortcutApplicationIDs.append(bundleID) }" in branch)
    require("ordered-removal", "next.shortcutApplicationIDs.removeAll { $0 == bundleID }" in branch)
    require("ratio-isolation", branch.count("tidyOverrides = false") == 2 and "if tidyOverrides && next.tidyCustom" in s)
    require("edge-ratio-isolation", "if id == TPSettingsCatalog.ID.triggerEdge.rawValue { tidyOverrides = false }" in s)
    require("all-app-override-cleanup", all(part in s for part in (
        'if next.applicationRatios[id] == globalRatio { next.applicationRatios[id] = nil }',
        'if next.applicationActivation[id] == globalActivation { next.applicationActivation[id] = nil }',
        'if next.applicationInterception[id] == globalInterception { next.applicationInterception[id] = nil }')))
    require("candidate-global-cleanup", all(part in s for part in (
        'if let write = originalWrite, case .flag(let value) = write.value',
        'if write.id == TPSettingsCatalog.ID.floatingActivation.rawValue { globalActivation = value }',
        'if write.id == TPSettingsCatalog.ID.interceptor.rawValue { globalInterception = value }')))
    require("no-browse-cleanup", 'if tidyOverrides && next.tidyCustom && (next != preferences || originalWrite != nil)' in s)
    noop = s.find("guard next != preferences || originalWrite != nil || ringWrite != nil || page != snapshot.page || filter != snapshot.filter else")
    candidate = s.find("let candidate = try Self.makeSnapshot")
    write = s.find("try bytes.write(to: url, options: .atomic)")
    commit = s.find("state = State(preferences: next, snapshot: candidate)")
    encode = s.find("let bytes = try JSONEncoder().encode(next)")
    unchanged = s.find("guard try Self.readJSON(url) == persistedJSON else")
    require("transaction-order", 0 <= noop < candidate < encode < unchanged < write < commit)
    require("suite-write-not-short-circuited", "guard next != preferences || originalWrite != nil || ringWrite != nil || page != snapshot.page || filter != snapshot.filter else" in s)
    require("immutable-seed", "private let callerHeaderIDs: [String]" in s and
            s.count("headerApplicationIDs: callerHeaderIDs,") == 2 and
            "headerApplicationIDs: snapshot.headerApplicationIDs" not in s)
    require("caller-seed-validation", "guard Set(headerApplicationIDs).count == headerApplicationIDs.count" in s and
            "headerApplicationIDs.allSatisfy({ initialApplicationIDs.contains($0) })" in s)
    require("row-initializer-compatible", "ratioPreferences: TPWindowPreferences?, shortcutEnabled: Bool? = nil," in c)
    require("header-consumption", "(headerApplicationIDs + preferences.shortcutApplicationIDs).filter" in s and
            "availableIDs.contains($0) && seen.insert($0).inserted" in s)
    require("old-refusals", 'case .openApplication:\n            throw TPSettingsInputError.invalid("应用打开必须使用现有精确 Scene 启动入口")' in s)
    require("activation-not-connected", ': .originalStored("独立应用覆盖已保存；系统服务请求接管与跳转提示 consumer 尚未接通")' in s)
    row = c.split('struct TPSettingsApplicationRow: View {', 1)[1].split('struct TPSettingsApplicationDetail:', 1)[0]
    require("shortcut-toggle", "onAction(.setApplicationShortcut(bundleID: application.bundleID, enabled: $0))" in row and
            'Toggle("加入应用盘", isOn:' in row and "浮窗激活" not in row and "onAction(.setApplicationEnabled" not in row)
    require("root-binding", "shortcutEnabled: connectedStore.map { $0.preferences.shortcutApplicationIDs.contains(app.bundleID) }" in r)
    hero = c.split('struct TPSettingsHero: View')[1].split('struct TPSettingsApplicationImage: View')[0]
    require("reorder-not-launch", "orderedIDs: snapshot.headerApplicationIDs" in r and
            'onAction(.swapApplicationShortcuts(' in hero and '.prefix(' not in hero and
            'onLaunchApplication' not in hero and 'DragGesture(' in hero and '.onEnded' in hero)
    require("existing-launch-path", 'try handler(bundleID)' in r and 'launchableApplicationIDs.contains(app.bundleID)' in r and
            'launchApplication(app.bundleID)' in r)
    require("swap-guard", 'snapshot.revision == revision' in s and
            'next.shortcutApplicationIDs.swapAt(from, to)' in s)
    require("apps-write", candidate < s.find('try originalBridge.writeApplicationIDs(') < commit)
    require("factory-empty-seed", "headerApplicationIDs: [], preferencesURL:" in e)
    require("honest-empty-prompt", "到用户或系统页，开启“加入应用盘”" in c and "尚无应用目录" not in c)
    actions = set(re.findall(r"^    case (\w+)", m.split("public enum TPSettingsAction", 1)[1].split("public struct TPSettingsSnapshot", 1)[0], re.M))
    cases = set(re.findall(r"\.(\w+)", s.split("switch action {", 2)[2].split("// Use the whole", 1)[0]))
    require("action-switch-coverage", actions <= cases)
    return failures


assert not contracts(SOURCES), contracts(SOURCES)
assert 'SBFluidSwitcherScreenEdgePanGestureRecognizer' in NATIVE_HOOK
assert '{Grabber, grabberTongue, receive, (IMP)observeDelegate<Grabber>' in NATIVE_HOOK
assert '{Admit, manager, receive, (IMP)observeDelegate<Admit>' in NATIVE_HOOK
assert 'Class manager = NSClassFromString(@"SBFluidSwitcherGestureManager");' in NATIVE_HOOK
for event, selector in [('HomeAction','_handleClickAndDragHomeGesture:'),('DeckAction','_handleDeckSwitcherPanGesture:'),('CompleteAction','handleTransitionRequestForGestureComplete:')]:
    assert f'{{{event}, manager, NSSelectorFromString(@"{selector}"), (IMP)arbitrateAction<{event}>, "v@:@"}}' in NATIVE_HOOK
assert 'touch.phase == UITouchPhaseBegan &&' in NATIVE_HOOK
assert 'observeScreenEdgePan' not in NATIVE_HOOK and 'emitPanOnce(Admit' not in NATIVE_HOOK
assert 'static bool emitPanOnce' in NATIVE_HOOK and 'lastTouchTimestamp == timestamp' in NATIVE_HOOK
delegate = NATIVE_HOOK.split('static BOOL observeDelegate(', 1)[1].split('\ntemplate<', 1)[0]
assert 'return E == Admit ? YES : NO;' in delegate and 'return downstream;' in delegate
assert delegate.count('((Original)previous[E])(target, selector, recognizer, touch)') == 1
assert delegate.index('const BOOL downstream =') < delegate.index('emitRing(E, recognizer, touch, target)')
assert 'if (downstream)' not in delegate, 'General recognizer admission is not an exclusive claim'
assert '"B@:q@@B@"' in NATIVE_HOOK and 'participantActive: Bool, manager: AnyObject?) -> Bool' in WINDOW_HOST
INPUT = (STAGE / 'source/TPSystemRingInput.swift').read_text()
assert 'contact === touch' in INPUT.split('if event == .grabber {')[1].split('}')[0]
assert 'proposals.setObject(Proposal(view, manager: manager), forKey: input)' in INPUT and 'proposal.view === view' in INPUT
assert 'candidate.manager === manager && candidate.down != nil' in INPUT and 'ownsSystemRingAction:input manager:manager' in NATIVE_HOOK
assert 'if event == .hit && touch?.view is TPRingEdgeHandleView' in WINDOW_HOST and 'phase == .pending && proposals.count == 0' in INPUT
assert 'if phase == .pending, contact === touch, proposals.count > 0 { return }' in INPUT and 'proposal.manager === manager' in INPUT
assert 'if proposals.count > 1' in INPUT and 'if phase == .pending' in INPUT and 'phase = .contending' in INPUT
assert 'touch.location(in: canvas)' in WINDOW_HOST and 'sharesDisplayBasis(canvas, screen: scene.screen)' in WINDOW_HOST
assert 'let canvas = stack.viewIfLoaded ?? view' in INPUT and 'owner.changed(input, in: canvas)' in INPUT
assert 'window.addSubview(stack.view)' in WINDOW_HOST and 'window.insertSubview(stack.view, at: 0)' not in WINDOW_HOST
assert 'if embedded {\n                stack.viewIfLoaded?.removeFromSuperview()' in WINDOW_HOST
CANVAS = (STAGE / 'source/TPWindowStackView.swift').read_text()
assert 'displayCanvasTransform(in: bar, screen: scene.screen) != nil' in WINDOW_HOST
assert 'close(a * d - b * c, 1)' in WINDOW_HOST and 'screen.fixedCoordinateSpace' in WINDOW_HOST
assert 'owner.synchronizeCanvasBasis() else {' in WINDOW_HOST
assert 'canvas.transform = transform' in WINDOW_HOST and 'canvas.center = center' in WINDOW_HOST
assert 'canvas.bounds = display' in WINDOW_HOST and 'canvas.synchronizeDisplayBasis = { [weak self]' in WINDOW_HOST
assert 'let windowPoint = convert(point, to: window)' in CANVAS and 'local = convert(windowPoint, from: window)' in CANVAS
assert CANVAS.index('let windowPoint =') < CANVAS.index('guard synchronizeDisplayBasis()') < CANVAS.index('super.hitTest(local,')
assert 'target !== self else { return nil }' in CANVAS
assert 'bar.windowScene === scene' in WINDOW_HOST and 'bars.count == 1' in WINDOW_HOST and '"StatusBarGroup"' in WINDOW_HOST
assert 'makeKeyAndVisible' not in WINDOW_HOST and 'keyWindow' not in WINDOW_HOST
assert 'input.handleRects.contains(where: { $0.contains(point) }) { return false }' in WINDOW_HOST
edge_gesture = EDGE_EDITOR.split('private func gesture(right: Bool)', 1)[1].split('static func frame(', 1)[0]
edge_end = edge_gesture.split('.onEnded { value in', 1)[1].split('\n            }', 1)[0]
assert 'guard let edit = drag' not in edge_end and 'guard let edit = commitDrag' in edge_end, 'Final commit must use its own gesture identity, not transient preview state'
assert 'commitDrag = current' in edge_gesture.split('.onChanged', 1)[1].split('.onEnded', 1)[0]
assert 'commitDrag =' not in edge_gesture.split('.updating($drag)', 1)[1].split('.onChanged', 1)[0]
assert 'range(edit, translation: value.translation)' in edge_end
edge_range = EDGE_EDITOR.split('private func range(_ edit: Drag, translation: CGSize)', 1)[1].split('private func gesture(', 1)[0]
assert 'Self.adjusted(' in edge_range and 'edit.initialRegions' in edge_range
assert 'canvas: edit.initialCanvas' in edge_range and 'direction: edit.initialDirection' in edge_range
assert all(value in edge_end for value in ('edit.start == value.startLocation', 'edit.initialRegions == regions', 'edit.initialCanvas == canvas', 'edit.initialDirection == direction'))
assert EDGE_EDITOR.count('.gesture(gesture(right: right))') == 1
# The system maps clientSettings.layers to ordered FBSceneLayer objects before notifying.
active_reader = SCENE_HOST.split('- (BOOL)sampleOriginalLayersForScene:(id)scene error:(NSError **)error {', 1)[1].split('\n}', 1)[0]
assert '_closed || scene != _scene || !_view' in active_reader and 'TPReadOrderedLayers(scene, _originalSourceLayers' in active_reader
assert '_originalContentViews, NO,' in active_reader and 'mountOriginalLayerViews:views contextIDs:ids sourceLayers:layers' in active_reader
layer_reader = SCENE_HOST.rsplit('static BOOL TPReadOrderedLayers(', 1)[1].split('\n}', 1)[0]
passive_reader = SCENE_HOST.split('@implementation TPNativeLaunchLayers {', 1)[1].split('@end', 1)[0]
assert 'TPReadOrderedLayers(scene, _layers, _ids, _views, YES,' in passive_reader
assert 'processBundleIdentifierForReturnedScene:scene error:error' in passive_reader
assert '(_scene && _scene != scene) || ![bundle isEqualToString:identifier]' in passive_reader
assert all(key in passive_reader for key in ['TPHostRequireMethod(object_getClass(scene)', 'isKeyboardLayer', 'contextID', 'initWithSceneLayer:'])
assert 'if (contextID == 0) continue;' in layer_reader and 'isKeyboardLayer]) continue;' in layer_reader
assert '[layerHostClass alloc] initWithSceneLayer:layer' in layer_reader and 'passive && ((UIView *)view).superview' in layer_reader
assert all(x not in passive_reader + layer_reader for x in ['activate]', 'submitInitial', 'updateSettings:', 'launchApplicationWithIdentifier:', 'createPresenterWith', 'snapshotView'])
assert '[(id<TPSceneHostSceneAPI>)scene layerManager]' in layer_reader and '[manager scene] != scene' in layer_reader
assert 'id layers = [manager layers];' in layer_reader and 'NSOrderedSet.class' in layer_reader and 'NSArray.class' in layer_reader
assert 'for (id layer in layers)' in layer_reader and 'if (!TPHostIsKindOfClass(layer, layerClass)) {' in layer_reader
assert 'UIAlertController' not in WINDOW_HOST and 'stack.present(' not in WINDOW_HOST
assert WINDOW_HOST.count('owner.settingsPresenter == nil, owner.launchTicket == nil') == 3
notice=WINDOW_HOST.split('private func showLaunchFailure(',1)[1].split('private func clearLaunchWait',1)[0]
assert 'label.isUserInteractionEnabled = false' in notice and 'label?.removeFromSuperview()' in notice
assert not any(x in WINDOW_HOST+CANVAS for x in ('launchAlert','cancelWait','feedbackControl','revealLaunchCancel','launchEntrance'))
assert 'homeSwipe(location:drag.location,' in CARD_RENDERER
assert 'predictedEnd:drag.predictedEndLocation' in CARD_RENDERER
assert 'homeSwipe(from:' not in CARD_RENDERER + GESTURE_CONTRACT
assert 'static func acceptsLeftCornerResetTapCount(_ count: Int) -> Bool { count == 2 }' in GESTURE_CONTRACT
assert 'acceptsLeftCornerResetTapCount(model.configuration.minimizeTapCount)' in CARD_RENDERER
# Singles must not depend on a simultaneous tap recognizer succeeding.
edge = CARD_RENDERER.split('private func edgeGesture(',1)[1].split('private func pressOrTap(',1)[0]
single = edge.split('let press = LongPressGesture(',1)[0]
assert 'consumeSingleRelease(' in single and 'onHomeMinimize()' in single and 'onRightCornerRatio(' in single
assert 'transient.capture' not in single.split('func singleRelease(',1)[1].split('let drag = DragGesture(',1)[0]
assert '.onEnded { drag in _ = singleRelease(drag) }' in single
assert 'if value.second != .hold, singleRelease(drag) { return }' in edge
assert 'TPRuntimeWindowHost.reportLaunchFailure(error)' in edge.split('case .down:',1)[1]
assert 'onRightCornerRatio(' not in edge[len(single):]
assert 'recognizeCornerLongPress(' in edge and 'onRightCornerRestart(capture)' in edge
assert 'rightHold(capture)' in edge and 'rightHold(capture, completed: true)' in edge
assert 'try requestRightCornerRestart(c)' in CARD_CONTROLLER
assert 'route.restartHoldRejected || !route.permitsRestartHold(touch)' in INPUT
assert '.contentShape(handle,eoFill:true)' in CARD_RENDERER
# The foreground call is synchronous: don't mistake sending the message for YES.
foreground = SCENE_HOST.split('- (BOOL)requestFullscreenBeforeSubmission:',1)[1].split('- (BOOL)holdsScene:',1)[0]
assert 'BOOL suspended = NO;' in foreground and '}, &accepted)) return NO;' in foreground
assert 'if (!accepted)' in foreground and '[self holdsScene:scene]' in foreground
owner = (STAGE / 'source/TPCardViewController.swift').read_text()
handoff = owner.split('private func requestHomeFullscreen(',1)[1].split('private func requestLeftCornerDrag(',1)[0]
assert handoff.index('try host.requestFullscreen(') < handoff.index('try stack.removeCard(self)')
assert 'self.sceneHost === host' in handoff and 'self.model.isConsumedHomeFullscreen(capture)' in handoff
assert handoff.count('currentRequest()') >= 3 and 'withdrawFloating(' not in handoff
assert 'asyncAfter' not in handoff and not re.search(r'\.(?:isHidden|alpha)\s*=(?!=)', handoff)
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

assert 'if (!passive && index == 0)' in layer_reader and 'BOOL resize = YES;' in layer_reader
assert layer_reader.count('setResizesHostedContext:') == 1
first_launch = (STAGE / 'source/TPRuntimeFirstLaunch.swift').read_text()
assert '等待' not in WINDOW_HOST + first_launch + EDGE_EDITOR + (STAGE / 'source/TPWindowModel.swift').read_text() + CARD_RENDERER
assert 'scene:didUpdateClientSettingsWithDiff:oldClientSettings:transitionContext:' in first_launch
assert 'sceneContentStateDidChange:' in first_launch and 'TPNativeSceneHost.stopObservingActivation(self, scene: scene)' in first_launch
assert 'if try !TPNativeSceneHost.readActive(scene).boolValue' in first_launch and 'try sampler.sample(scene, bundleID: identifier)' in first_launch
assert 'windowOwner, try TPRuntimeWindowHost.currentOwner() === windowOwner' in first_launch and 'configurationIsCurrent()' in first_launch
wait=WINDOW_HOST.split('func observeFirstLaunch(',1)[1].split('public enum ActionRequestError',1)[0]
assert wait.index('let deadline = start + .seconds(10)') < wait.index('launchTicket = ticket') < wait.index('asyncAfter(deadline: deadline)') < wait.index('ticket.failIfStillWaiting(')
assert wait.count('self.launchTicket === ticket') == 2 and 'self.clearLaunchWait(ticket)' in wait
assert not any(key in wait for key in ['UIButton','addSubview','reportLaunchFailure','showLaunchFailure','animateEntry'])
assert 'Self.logAppLaunchFailure(error)' in wait and 'clearLaunchWait(ticket)' in WINDOW_HOST
assert 'TPCardEdgeSurface(handle:handle,region:region,owner:content)' in CARD_RENDERER
assert 'region.apply(to: view)' in CARD_RENDERER and '!contentPath.contains(point)' in CARD_RENDERER
assert 'band.contains(point, using: .evenOdd)' in CARD_RENDERER
assert 'source.convert(touch.location(in: source), to: scene.screen.fixedCoordinateSpace)' in WINDOW_HOST
assert 'try launchShortcut(self, bundle, orientation, origin, stillSelected)' in INPUT
assert 'takePreviewOrigin()' in WINDOW_HOST and 'let animateCard = !presentedPreview' in first_launch
assert 'if animateCard, let origin { mounted.animateFirstEntry(from: origin) }' in first_launch
assert 'guard !presentedPreview else' in first_launch and 'presentedPreview = true' in first_launch
assert not any(x in CARD_CONTROLLER+CARD_RENDERER+WINDOW_HOST for x in ('launchBanner','launch.remove','entrySurface','TwinPane.entry','scheduleLaunchNotice'))
assert 'content.isMounted(in: root) || self.content.launchCover?.isDescendant(of: root) == true' in CARD_CONTROLLER
assert 'var hasContent: Bool { !views.isEmpty }' in (STAGE/'source/TPCardContent.swift').read_text()
panel=WINDOW_HOST.split('func showLaunchLayers(',1)[1].split('func observeFirstLaunch(',1)[0]
assert all(token in panel for token in ['guard !views.isEmpty','stack.beginSceneMount(scene)','frame.width < canvas.bounds.width','frame.height < canvas.bounds.height', 'panel.isUserInteractionEnabled = false', 'panel.accessibilityElementsHidden = true', 'panel.addSubview(view)', 'panel.clipsToBounds = true'])
assert 'layers?.removeFromSuperview()' in WINDOW_HOST and 'TPRuntimeFirstLaunch.cancelPending(for: self)' in WINDOW_HOST
assert 'BOOL suspended = YES;' in SCENE_HOST and 'Scene lost activation before initial dispatch.' in SCENE_HOST
print('PASSIVE_LAUNCH_SOURCE_CONTRACT_PASS realScene=false swiftExecuted=false')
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
    ("store", "case .setOption, .setRingParameter, .setApplicationRatio, .setApplicationEnabled,\n                 .setApplicationInterception, .setApplicationShortcut, .swapApplicationShortcuts:", "case .setOption, .setRingParameter, .setApplicationRatio, .setApplicationShortcut:", "retired-gate"),
    ("store", "case let .setApplicationShortcut(bundleID, enabled):\n            guard TPWindowPreferences.validShortcutID(bundleID)", "case let .setApplicationShortcut(bundleID, enabled):\n            guard true", "directory-validation"),
    ("store", "if !next.shortcutApplicationIDs.contains(bundleID)", "if true", "append-once"),
    ("store", "next.shortcutApplicationIDs.removeAll { $0 == bundleID }", "", "ordered-removal"),
    ("store", "tidyOverrides = false\n        case let .setApplicationEnabled", "tidyOverrides = true\n        case let .setApplicationEnabled", "ratio-isolation"),
    ("store", "if id == TPSettingsCatalog.ID.triggerEdge.rawValue { tidyOverrides = false }", "", "edge-ratio-isolation"),
    ("store", "guard next != preferences || originalWrite != nil || ringWrite != nil || page != snapshot.page || filter != snapshot.filter else", "guard true else", "suite-write-not-short-circuited"),
    ("store", "guard try Self.readJSON(url) == persistedJSON else", "guard true else", "transaction-order"),
    ("store", "try bytes.write(to: url, options: .atomic)", "", "transaction-order"),
    ("store", "headerApplicationIDs: callerHeaderIDs,", "headerApplicationIDs: snapshot.headerApplicationIDs,", "immutable-seed"),
    ("store", "(headerApplicationIDs + preferences.shortcutApplicationIDs).filter", "headerApplicationIDs.filter", "header-consumption"),
    ("store", "availableIDs.contains($0) && seen.insert($0).inserted", "seen.insert($0).inserted", "header-consumption"),
    ("store", "case .openApplication:", "case .openApplication where false:", "old-refusals"),
    ("store", ': .originalStored("独立应用覆盖已保存；系统服务请求接管与跳转提示 consumer 尚未接通")', ': .connected', "activation-not-connected"),
    ("components", "onAction(.setApplicationShortcut(bundleID:", "onAction(.setApplicationEnabled(bundleID:", "shortcut-toggle"),
    ("root", "try handler(bundleID)", "return", "existing-launch-path"),
    ("components", "onAction(.swapApplicationShortcuts(", "onLaunchApplication(", "reorder-not-launch"),
    ("store", "snapshot.revision == revision", "true", "swap-guard"),
    ("store", "try originalBridge.writeApplicationIDs(", "try droppedWriter(", "apps-write"),
    ("store", "guard Set(headerApplicationIDs).count == headerApplicationIDs.count", "guard true", "caller-seed-validation"),
    ("components", "ratioPreferences: TPWindowPreferences?, shortcutEnabled: Bool? = nil,", "ratioPreferences: TPWindowPreferences?, shortcutEnabled: Bool?,", "row-initializer-compatible"),
    ("store", "if next.applicationActivation[id] == globalActivation { next.applicationActivation[id] = nil }", "", "all-app-override-cleanup"),
    ("store", "if next.applicationInterception[id] == globalInterception { next.applicationInterception[id] = nil }", "", "all-app-override-cleanup"),
    ("store", "if write.id == TPSettingsCatalog.ID.floatingActivation.rawValue { globalActivation = value }", "", "candidate-global-cleanup"),
    ("store", "if tidyOverrides && next.tidyCustom && (next != preferences || originalWrite != nil)", "if next.tidyCustom", "no-browse-cleanup"),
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
    "source/TPFirstLaunchRequest.swift",  # A32 explicit existing-Scene admission; frozen Cloud57 hashes retained.
    "source/TPSceneBindingCompileChecks.swift",  # A33 two MainActor probe annotations only.
    "native/TPRuntimeSceneCapture.mm", "source/TwinPaneChangedTransition.swift",
    "source/TPSystemRingInput.swift", "native/TPRuntimeWindowHook.mm", "source/TwinPaneOwnedRingIcons.swift", "source/TwinPaneOwnedRingView.swift",
    "source/TwinPaneRingState.swift", "source/TwinPaneRingWindowIcons.swift"}
expected_changed |= {
    "source/TwinPaneRingItemLayout.swift", "source/TwinPanePinnedSelection.swift", "source/TwinPaneRingTripleTap.swift",
    "source/TPGeometry.c", "source/TPGeometry.h", "source/TPNativeCanvasView.swift",
    "source/TPRuntimeLaunchConfiguration.swift", "source/TPRuntimeRingController.swift", "source/TPRuntimeRingRootView.swift",
    "source/TPGestureContract.swift", "source/TPCardContent.swift", "source/TPWindowStackController.swift", "source/TPWindowStackView.swift",
    "source/TPRuntimeWindowHost.swift", "source/TPRuntimeFirstLaunch.swift", "source/TPCardViewController.swift",
    "ui/Tests/RingOwnedChecks.swift", "ui/Tests/TPSettingsBackendChecks.swift", "ui/Tests/TPSettingsModelMain.swift", "ui/Tests/TPCardContentChecks.swift"}
expected_changed.add('source/TwinPaneRingDragGesture.swift')
expected_changed.add('ui/Tests/TPHomeTapChecks.swift')  # One tap by default; explicit legacy two-tap fixture.
expected_changed |= {"source/TPCardHitRegion.swift", "source/TPCardRootView.swift", "native/TPRuntimeApplications.h"}
assert set(changed) == expected_changed, ("unexpected production change", sorted(set(changed)-expected_changed), sorted(expected_changed-set(changed)))
for relative in changed:
    print("CHANGED_SHA256", relative, hashlib.sha256((STAGE / relative).read_bytes()).hexdigest())
print(f"BASELINE_SCOPE_PASS total={len(baseline)} changed={len(changed)} unchanged={len(baseline)-len(changed)} runtimeEntryDiagnosed=true")
swift_tests = (ROOT / "tests/TPApplicationShortcutChecks.swift").read_text()
for token in ["TPRuntimeSettingsEntry.makeHostStore", "store.apply(.setApplicationShortcut", "JSONDecoder().decode(TPWindowPreferences.self",
              "store.$state.dropFirst().sink", "blocked.$state.dropFirst().sink", "store.preferences.forLaunch", ".setApplicationEnabled(bundleID:"]:
    assert token in swift_tests, ("production Swift test missing", token)
print("APPLE_SWIFT_TEST_SOURCE_PRESENT execution=NOT_RUN build=NOT_RUN privateLaunch=NOT_TESTED")

# A40 semantic integration: source contracts, not UIKit/runtime evidence.
panel = WINDOW_HOST.split('func showLaunchLayers(',1)[1].split('func observeFirstLaunch(',1)[0]
assert 'let canvas = stack.viewIfLoaded' in panel and 'synchronizeCanvasBasis() else' in panel
assert 'canvas.addSubview(panel)' in panel and 'prior.superview === canvas' in panel
assert 'window.addSubview(panel)' not in panel and 'window.insertSubview(panel' not in panel
assert 'canvas.bounds.contains(frame)' in panel
assert 'canvas.bringSubviewToFront(button)' not in WINDOW_HOST
assert 'self.window.bringSubviewToFront(label)' in WINDOW_HOST
close = CARD_CONTROLLER.split('public func beginClosing(',1)[1].split('/// Owner-driven mini entry.',1)[0]
fallback = close.split('withCapInsets: .zero) else {',1)[1].split('if retired { return true }',1)[0]
assert 'NSLog(' in fallback and 'try stack.removeCard(self)' in fallback and 'return true' in fallback
assert 'throw ' not in fallback, 'Animation unavailability must not veto a close'
assert 'snapshot.isUserInteractionEnabled = false' in close and 'snapshot.accessibilityElementsHidden = true' in close
assert 'snapshot.clipsToBounds = true' in close and 'snapshot.frame = frame' in close
assert 'catch { snapshot.removeFromSuperview(); throw error }' in close
assert close.index('do { try stack.removeCard(self) }') < close.index('if UIAccessibility.isReduceMotionEnabled') < close.index('UIView.animateKeyframes(')
reduced = close.split('if UIAccessibility.isReduceMotionEnabled {',1)[1].split('let blur =',1)[0]
assert 'UIView.animate(withDuration: 0.12' in reduced and 'snapshot.alpha = 0' in reduced
assert all(token not in reduced for token in ['snapshot.center =', 'snapshot.transform =', 'UIBlurEffect', 'UIVisualEffectView'])
flight = close.split('if UIAccessibility.isReduceMotionEnabled',1)[1]
assert all(token not in flight for token in ['self', 'sceneHost', 'root.', 'stack.', 'asyncAfter', 'while '])
assert close.count('completion: { _ in snapshot.removeFromSuperview() }') == 2
assert 'TPOriginalCornerMarks' not in CARD_RENDERER
assert '.stroke(Color.black' not in CARD_RENDERER
assert '.clipShape(RoundedRectangle(cornerRadius:c.cornerRadius,style:.continuous))' in CARD_RENDERER
assert '.gesture(edgeGesture(canvas:canvas,epoch:gestureEpoch,frame:base))' in CARD_RENDERER
assert '暂不支持重启应用' not in CARD_RENDERER and 'unsupportedRestart' not in CARD_RENDERER
# The exit notification is not an attachment or content receipt. Check the
# actual order, not just the presence of private selector names.
restart_native = SCENE_HOST.split('- (BOOL)requestRestartForBundleIdentifier:', 1)[1].split('+ (BOOL)requestSuspendedLaunch', 1)[0]
assert all(x in restart_native for x in ('"v24@0:8@16"', '"v44@0:8q16B24@28@?36"', 'method_getTypeEncoding',
    'unique != scene', 'live != client', 'foreground == client', '!current(scene, client, beforeDeactivation)', 'completion:^(BOOL exited)'))
assert restart_native.index('if (!validate(YES))') < restart_native.index('deactivateWithTransitionContext:nil') < restart_native.index('if (!validate(NO))') < restart_native.index('_killForReason:(NSInteger)1 andReport:NO withDescription:nil')
assert restart_native.count('_killForReason:(NSInteger)1') == 1 and 'dispatch_async(dispatch_get_main_queue()' in restart_native
assert 'self.retireForSceneInvalidation()\n            ended?(true)' in CARD_CONTROLLER and 'ended?(false)' in CARD_CONTROLLER
restart = WINDOW_HOST.split('private func reopenIfReady(', 1)[1].split('// A release point', 1)[0]
assert restart.index('restart === job, job.exited, job.invalidated, !job.opening') < restart.index('job.opening = true') < restart.index('TPRuntimeFirstLaunch.open(')
assert 'guard exited else { stopRestart(' in WINDOW_HOST and 'restart === job, !job.opening' in WINDOW_HOST
assert 'scene !== old.scene' in WINDOW_HOST and 'client !== old.client' in WINDOW_HOST
assert 'restart.exited, restart.invalidated, existingScene == nil' in first_launch and first_launch.count('requireReplacement(scene)') >= 2
assert first_launch.index('pending[identifier] = binding') < first_launch.index('owner.handoffRestart(restart)') < first_launch.index('binding.request.request(')
print('A58_RESTART_SOURCE_CONTRACT_PASS swiftExecuted=false realScene=false')
print('A40_INTEGRATION_SOURCE_CONTRACT_PASS fixedCanvas=true snapshotFallback=true retireBeforeFlight=true reduceMotion=true swiftExecuted=false')
animation = (Path(__file__).resolve().parent / 'TPAnimationUIKitChecks.swift').read_text()
cloud = (Path(__file__).resolve().parents[1] / 'CloudMain.swift').read_text()
runner = (Path(__file__).resolve().parents[1] / 'run_simulator.py').read_text()
assert len(re.findall(r'\btry check\(', animation)) == 8 and 'guard checks == 8' in animation
assert 'flights.count == 1 && flights.allSatisfy' in animation and 'native.window == nil' in animation
assert '650_000_000' in animation and 'link?.invalidate(); link = nil' in animation
assert 'TPAnimationUIKitChecks.run(in: stack)' in cloud
assert 'TWINPANE_NATIVE_LAYOUT_REUSE_PASS unchangedWrites=0 resized=true actualUIKit=true realScene=false' in animation
assert 'TWINPANE_ANIMATION_LIFECYCLE_PASS checks=8 realScene=false systemTouch=false physicalFrameRateValidated=false' in cloud
marker = 'TWINPANE_ANIMATION_LIFECYCLE_PASS checks=8 realScene=false systemTouch=false physicalFrameRateValidated=false'
assert cloud.count(marker) == runner.count(marker) == 1
assert runner.count('TPAnimationUIKitChecks.swift') == 1 and "*extra_swift])" in runner
assert "'tests/'+name in test_hashes" in runner and "shutil.copyfile(D/'tests'/name,S/name)" in runner
assert "script.replace(anchor,anchor.replace('RingOwnedChecks.swift','RingOwnedChecks.swift '+additional,1))" in runner
print('A40_ANIMATION_FIXTURE_WIRED_PASS checks=8 swiftExecuted=false physicalFrameRateValidated=false')
model_source = (STAGE / 'source/TPWindowModel.swift').read_text()
release_gate = model_source.split('func consumeSingleRelease(',1)[1].split('// An eligible release',1)[0]
consume_gate = model_source.split('func consumeShortRelease(',1)[1].split('@discardableResult',1)[0]
assert 'duration < TPGestureContract.longPressMinimumDuration' in release_gate
assert 'endingGesture(origin:capture.origin,time:time,epoch:capture.epoch) == capture' in release_gate
assert 'return consumeShortRelease(capture,translation:translation)' in release_gate
assert 'consumedHomeTap != capture.id' in consume_gate and 'consumedHomeTap=capture.id' in consume_gate
assert consume_gate.index('consumedHomeTap != capture.id') < consume_gate.index('consumedHomeTap=capture.id')
assert 'defer { if model.gestureCapture == capture { model.gestureCapture=nil } }' in single
print('A40_SINGLE_CONTACT_SOURCE_CONTRACT_PASS sharedReceipt=true consumeOnce=true swiftExecuted=false')
ring_drag = (STAGE / 'source/TwinPaneRingDragGesture.swift').read_text()
ring_changed = ring_drag.split('.onChanged {',1)[1].split('.onEnded {',1)[0]
assert ring_changed.count('state.wrappedValue.dragChanged(translation: translation)') == 1
assert 'withAnimation' not in ring_changed and 'Transaction(animation' not in ring_changed
print('A40_RING_DIRECT_TRACKING_SOURCE_CONTRACT_PASS sampleAnimation=false swiftExecuted=false systemTouch=false')
assert 'static let closeFlightDuration: TimeInterval = 0.28' in CARD_CONTROLLER
assert 'UIView.animateKeyframes(withDuration: Self.closeFlightDuration' in close
assert 'closeFlightDuration == 0.28' in animation
print('A40_CLOSE_FLIGHT_DURATION_PASS configured=0.28 referenceResponse=0.25 SwiftExecuted=false deviceParity=false')

assert 'point = start' in WINDOW_HOST and 'if !owner.cardContains(canvasPoint: start)' not in WINDOW_HOST
assert 'if !handleRects.contains(where:' in INPUT and 'let route = cardHit(point, sample: sample)' in INPUT
assert 'try deliverCard(route, event, input' in INPUT and 'sample === contact' in INPUT and 'proposal.down != nil' in INPUT
assert 'route.current(in: stack)' in INPUT and 'self.cardRoute === route' in INPUT
assert 'model.cardRegion(at:' in CARD_CONTROLLER and 'model.cardRegion(at:' in CARD_RENDERER
assert CARD_RENDERER.count('model.panOwner == nil') == 4 and 'guard panOwner == nil' in model_source
assert 'guard model.panOwner == nil, capture.region == TPGestureRightCorner' in edge
assert 'TPGestureContract.homePan(velocity)' in CARD_CONTROLLER and 'input.velocity(in: canvas)' in INPUT
assert 'v.y < -400' in GESTURE_CONTRACT and 'v.y > 400' in GESTURE_CONTRACT and 'abs(v.x) < 2 * abs(v.y)' in GESTURE_CONTRACT
assert 'cardRoute(in: borrowed' in cloud and 'TWINPANE_SYSTEM_CARD_ROUTE_PASS' in runner
print('SYSTEM_CARD_ROUTE_STATIC_ONLY noSimulation=true')

# A59: source wiring only. UIKit behavior is exercised by TPCardContentChecks
# in the cloud; these checks must not label a cover as a Scene/content receipt.
def cover_contract(launch, host, controller, content, native):
    return all((
        'UILaunchStoryboardName' in native,
        'instantiateInitialViewController' in native and 'loadNibNamed:name' in native,
        '_applicationIconImage' not in native,
        launch.index('pending[identifier] = binding') < launch.index('TPRuntimeApplicationCatalog.launchCover(for: identifier)') < launch.index('try binding.request.request('),
        'launchCover: windowOwner.takeLaunchCover(self)' in launch,
        '_ = windowOwner?.takeLaunchCover(self)' in launch,
        'held.view.transform = .identity' in host and 'held.panel.removeFromSuperview()' in host,
        'if let launchCover { try card.installLaunchCover(launchCover) }' in host,
        'var hasContent: Bool { !views.isEmpty }' in content,
        'views.contains { $0 === candidate }' in content,
        'canvas.insertSubview(cover, at: 0)' in content,
        'floatingActivity == .running, content.launchCover != nil' in controller,
        'DispatchQueue.main.asyncAfter(deadline: .now() + 2)' in controller,
    ))
cover_native = (STAGE/'native/TPRuntimeApplications.mm').read_text().split('+ (UIView *)launchCoverForBundleIdentifier:', 1)[1].split('+ (NSArray<NSDictionary', 1)[0]
cover_content = (STAGE/'source/TPCardContent.swift').read_text()
cover_sources = [first_launch, WINDOW_HOST, CARD_CONTROLLER, cover_content, cover_native]
assert cover_contract(*cover_sources)
for index, old, new in [
    (0, 'launchCover: windowOwner.takeLaunchCover(self)', 'launchCover: nil'),
    (0, '_ = windowOwner?.takeLaunchCover(self)', ''),
    (1, 'held.view.transform = .identity', ''),
    (2, 'floatingActivity == .running, content.launchCover != nil', 'content.launchCover != nil'),
    (3, 'var hasContent: Bool { !views.isEmpty }', 'var hasContent: Bool { !views.isEmpty || launchCover != nil }'),
    (3, 'canvas.insertSubview(cover, at: 0)', 'canvas.addSubview(cover)'),
    (4, 'UILaunchStoryboardName', 'CFBundleIconName'),
]:
    variant = cover_sources.copy()
    assert old in variant[index]
    variant[index] = variant[index].replace(old, new)
    assert not cover_contract(*variant), ('missed cover wiring negative', index, old)
print('A59_LAUNCH_BACKGROUND_SOURCE_WIRING_PASS negatives=7 UIKitExecuted=false')
import runpy
runpy.run_path(str(ROOT/'tests/check_restart_gate.py'))
