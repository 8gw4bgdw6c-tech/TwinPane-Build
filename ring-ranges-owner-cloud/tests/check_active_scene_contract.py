from pathlib import Path
import sys
ROOT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1] / "stage"
hook = (ROOT / "native/TPRuntimeWindowHook.mm").read_text()
monitor = (ROOT / "native/TPRuntimeActiveSceneBootstrap.mm").read_text()
policy = (ROOT / "native/TPActiveSceneSelection.h").read_text()
host = (ROOT / "source/TPRuntimeWindowHost.swift").read_text()
build = (ROOT / "build-native.sh").read_text()
state_tests = (ROOT / "run-state-tests.sh").read_text()


checks = 0

def require(condition, message):
    global checks
    if not condition:
        raise AssertionError(message)
    checks += 1


entry_start = hook.index('extern "C" BOOL TPRuntimeInstallWindowHostHook')
entry_end = hook.index("#if TP_RUNTIME_WINDOW_HOOK_ENTRY", entry_start)
entry = hook[entry_start:entry_end]
require("TPRuntimeInstallActiveSceneBootstrap(error)" in entry,
        "runtime entry must install the active-scene bootstrap")
require("UIStatusBarWindow" not in entry and "TPBindExistingVisibleWindow" not in entry,
        "runtime entry must not depend on a status-bar window")
require("activeBridgeABI" in entry and "retireBridgeABI" in entry,
        "bind and retire bridge ABIs must both be guarded")

require("application.connectedScenes" in monitor,
        "selection must be restricted to connected scenes")
require("UISceneActivationStateForegroundActive" in monitor,
        "selection must require foreground-active state")
require("selectExactlyOneForegroundActive" in monitor,
        "selection must use the shared exact-one policy")
require("Outcome::ambiguous" in monitor and "multiple foreground-active Scenes" in monitor,
        "multiple active scenes must fail closed")
require("UISceneWillDeactivateNotification" in monitor and
        "UISceneDidDisconnectNotification" in monitor,
        "scene deactivation/disconnection must retire the owner")
require("TPRequestRetireExactScene" in monitor and "gBoundScene != scene" in monitor,
        "retirement must be owner-scene exact")
require("gBootstrapGeneration" in monitor and "generation != gBootstrapGeneration" in monitor,
        "stale/reentrant lifecycle work must be rejected")
for forbidden in ("UIStatusBarWindow", "keyWindow", "makeKeyAndVisible",
                  "requestSceneSessionActivation", "_createScene"):
    require(forbidden not in monitor, f"forbidden bootstrap path present: {forbidden}")

require("activeScenes.count == 1, activeScenes.first === scene" in host,
        "host must independently recheck unique active scene identity")
require("let source = owner.ownedBootstrapSource" in host and
        "owner.sourceWindow === source" in host,
        "host reuse must retain the exact owned source window")
require("source.isHidden = false" in host and "source.alpha = 0.01" not in host,
        "owned source must be explicit-visible, not nearly transparent bootstrap")
require("source.isUserInteractionEnabled = false" in host and
        "source.accessibilityElementsHidden = true" in host,
        "owned source must not intercept interaction/accessibility")
require("@objc(retireActiveScene:error:)" in host and
        "owner.sourceWindow === source, source.windowScene === scene" in host,
        "retire bridge must require the exact owned source and scene")
require("TPRuntimeActiveSceneBootstrap" in build and
        "TPRuntimeActiveSceneBootstrap" in state_tests,
        "new native monitor must be compiled and linked by candidate scripts")

require('try?' not in host,
        "host retirement errors must remain visible")
require('if (!TPRequestRetireExactScene(gBoundScene,' in monitor,
        "failed retirement must stop scene replacement")
require('if (generation != gBootstrapGeneration) return false;' in monitor,
        "stale retirement must not clear a successor reservation")
require('if (generation != gBootstrapGeneration) return;' in monitor,
        "stale bind result must not retire a successor")
settings_entry = (ROOT / "native/TPRuntimeSettingsEntry.mm").read_text()
preferences = (ROOT / "preferences/TPPreferencesController.m").read_text()
for status in ('noActiveScene','multipleActiveScenes','activeSceneBridgeUnavailable','activeSceneBindingFailed'):
    full='com.twinpane.settings.status.'+status
    require(full in settings_entry and preferences.count(full)==2,
            f"{status} must be emitted, registered and displayed")
require('CFNotificationCenterRemoveEveryObserver' in preferences,
        "Preferences must unregister all its status observations")
require('(owner.ownedBootstrapSource == nil || scene.activationState == .foregroundActive)' in host,
        "inactive owned Scene must not pass currentOwner before notification teardown")
print(f"active-scene bootstrap source contracts: PASS ({checks} checks)")
