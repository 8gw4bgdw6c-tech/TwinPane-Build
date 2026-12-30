#!/usr/bin/env python3
"""Offline source contracts, never compile or execute uploaded code."""
import json, os, re
from pathlib import Path
root = Path(os.environ.get('TP_TEST_STAGE', str(Path(__file__).resolve().parents[2] / 'stage')))
def text(name):
    p = root / name
    return p.read_text() if p.exists() else ''
catalogue=text('source/TwinPaneShortcutDefinitions.swift')
identifiers=dict(re.findall(r'^    case (\w+) = "(system-tool:[\w-]+)"$',catalogue,re.M))
routes=dict(re.findall(r'^        case \.(\w+): return \("[^"]+", "[^"]+", (.+)\)$',catalogue,re.M))
host=text('source/TPRuntimeWindowHost.swift')
controls=text('native/TPSystemControls.mm')
requests=text('native/TPShortcutRequests.mm')
store=text('ui/TPSettingsStore.swift')
consumer=text('source/TwinPaneRingState.swift')
editor=text('ui/TPConnectedSettings.swift')
checks = {
    'catalogue-and-supported': len(identifiers)==len(set(identifiers.values()))==37 and identifiers.keys()==routes.keys() and sum(r!='nil' for r in routes.values())==24 and sum(r!='nil' and k!='record' for k,r in routes.items())==23,
    'recording-selected-confirmation': routes['record']=='.recording' and identifiers['record']=='system-tool:screen-recording' and 'guard approved, authorized' in host and 'try owner.recording.submit(' in host and 'owner.closeShortcutPanel(mounted)' in host and '.recordingControls' not in host,
    'recording-system-only': 'startSystemRecordingWithMicrophoneEnabled:handler:' in controls and 'stopSystemRecording:' in controls and 'uint8_t microphone = 0;' in controls and 'Read(state) != (start ? 0 : 1) || !gate()' in controls and 'startCapture' not in controls and 'controlCenter.rawValue' not in catalogue,
    'recording-has-bound-state': 'self.pending == ticket' in catalogue and 'startedHere && active == 1 && captured' in catalogue and 'TPRecordingShortcut.icons(' in text('source/TwinPaneOwnedRingView.swift'),
    'toggle-and-order': 'TPShortcutEditor(store: store)' in text('ui/TPSettingsRoot.swift') and '.moveSystemShortcut(action, to: target, revision: revision)' in editor and 'slots.insert(.systemShortcut(action), at: target)' in store,
    'inactive-rejected': 'guard action.isSupported else' in store and 'systemShortcuts.allSatisfy(\\.isSupported)' in text('source/TPWindowPreferences.swift') and 'TPSystemShortcut(rawValue: $0), action.isSupported' in text('source/TPOriginalPreferences.swift'),
    'mixed-ring-live': 'shortcutSlots(apps: apps, tools: tools)' in consumer and 'windows.map(TPRingItem.window) + shortcuts' in consumer and 'shortcutOccupants != occupied' in consumer,
    'system-bridge': sum(v=='.control' for v in routes.values())==11 and all(identifiers[k] in controls for k,r in routes.items() if r=='.control') and 'TPSystemControls.perform(action.rawValue, whileCurrent: releaseValid)' in host and controls.count('[write invoke];')==1 and 0<controls.find('if (!gate())')<controls.find('[write invoke];'),
    'requests': sum(v=='.request' for v in routes.values())==5 and all(identifiers[k] in requests for k,r in routes.items() if r=='.request') and 'TPShortcutRequests.submit(action.rawValue, whileCurrent: releaseValid)' in host and 'UIPasteboard' not in requests and 'CFNotificationCenterPostNotification' in requests,
    'four-literal-urls': sum(v.startswith('.open(') for v in routes.values())==4 and host.count('application.open(url, options: [:])')==1 and 'owner.urlTicket === ticket' in host,
    'search-selected-only': routes.get('appSearch')=='.search' and 'input.searchDirectory(whileCurrent: releaseValid)' in host and 'owner.openApplication(id, orientation: orientation, settings: settings, beforeSubmission: valid)' in host,
    'settings-or-exact-tool-hit': 'panel.viewIfLoaded === layer && panel.parent === owner.stack' in host and 'TPRuntimeWindowHost.ownsSettingsLayer(child, in: self) ? target : nil' in host and 'owner.ringSettings === store && store.isModifyingRing' in host,
    'catalogue-regression': 'for tool in TPSystemShortcut.allCases' in text('ui/Tests/TPSystemShortcutChecks.swift') and 'TPMixedShortcutChecks.run()' in text('ui/Tests/RingOwnedChecks.swift'),
    'typed-opt-in-default-empty': 'var systemShortcuts: [TPSystemShortcut] = []' in text('source/TPWindowPreferences.swift'),
    'independent-suite-key': 'TwinPaneSystemShortcutsV1' in text('source/TPOriginalPreferences.swift'),
    'settings-user-toggle': 'store.apply(.setSystemShortcut(' in text('ui/TPConnectedSettings.swift'),
    'ring-real-item': 'case systemShortcut(TPSystemShortcut, UIImage)' in text('source/TPRingWindowItem.swift'),
    'ring-consumes-enabled': 'settings.preferences.systemShortcuts' in text('source/TwinPaneRingState.swift'),
    'admitted-release-dispatch': 'try systemShortcut(self, action, stillSelected)' in text('source/TPSystemRingInput.swift'),
    'host-exact-input': 'owner.ringController?.systemInput === input' in text('source/TPRuntimeWindowHost.swift') and 'static func openRingSystemShortcut(' in text('source/TPRuntimeWindowHost.swift'),
    'actual-brightness-write': 'screen.brightness = CGFloat(value)' in text('source/TPShortcutAdjustmentController.swift'),
    'typed-volume-bridge': 'try TPSystemVolume.make()' in text('source/TPShortcutAdjustmentController.swift') and 'currentRouteHasVolumeControl' in text('native/TPSystemVolume.mm') and 'setVolumeTo:forCategory:' in text('native/TPSystemVolume.mm'),
    'no-initial-write': 'func setPercent(' in text('source/TPShortcutAdjustment.swift') and 'try write(percent / 100)' in text('source/TPShortcutAdjustment.swift'),
    'swift-regression-source': (root/'ui/Tests/TPSystemShortcutChecks.swift').exists(),
}
print(json.dumps({'scope':'SOURCE_CONTRACT_ONLY_NOT_SWIFT_OR_DEVICE_EXECUTION','checks':checks,'passed':sum(checks.values()),'total':len(checks)}, indent=2))
raise SystemExit(0 if all(checks.values()) else 1)
