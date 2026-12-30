# A42 edge and outer card XCUITest wiring — source only, NOT executed

A42 supersedes the single-test prototype below. The current gate is **five passed / zero failed / zero skipped**, with a real nonempty xcresult. Sources are enumerated by the generator against this revision of `stage/run-state-tests.sh`; earlier source/object counts below describe the historical prototype only. Four tests exercise the outer card; the fifth exercises the trigger editor. No result here is a physical-device claim.

## Files
- `generate_project.py`: pure Python; extracts the exact declared Swift/native/framework list from the caller's prepared stage/run-state-tests.sh; creates a fresh .xcodeproj with app + native UI-testing target + shared scheme. No XcodeGen/CocoaPods/SPM/new framework. The tested input has 74 existing Swift + 8 native inputs, plus fixture entry/view. All stage headers are copied beside them. Only copied RingOwnedChecks @main is removed; no console tests are invoked.
- `FixtureApp.swift`: standalone UIKit app/Scene entry; uses the existing TPTriggerEditorFixture. Deliberately excludes CloudMain because its startup Task eventually exits the app. No synthetic gesture delivery.
- `run_xcuitest.py`: default is PLAN ONLY. --execute is cloud-Mac-only, verifies Xcode recognizes both targets and the shared scheme, requires SDK/runtime18.5, uses deployment16.3; calls standard xcodebuild test (not a handmade xctestrun). Xcode owns app/runner assembly. No uploads/network/provisioning commands. Simulator signing is disabled. With no --destination-id, creates and finally removes only its own iPhone16 Simulator.
- `verify_project.py`: independent emitted OpenStep parser, XML/plist/source/dependency checks; NOT Xcode validation.

## Future authorized cloud invocation
Use the **current prepared cloud stage**, not the generated local contract copy or stale archive:

```sh
EDGE=/absolute/path/to/edge-work/ci/edge-xcuitest
PREPARED_STAGE=/absolute/path/to/current/prepared/stage
OUT=/absolute/path/to/new/edge-ui-output
python3 "$EDGE/generate_project.py" --stage "$PREPARED_STAGE" --tests "$EDGE/../tests" --output "$OUT/project"
python3 "$EDGE/verify_project.py" "$OUT/project"
# Omit --execute for a harmless command plan.
python3 "$EDGE/run_xcuitest.py" --project "$OUT/project/TPTriggerEditor.xcodeproj" --output "$OUT/results" --execute
```

Run on a cloud Mac only after separately authorizing actual cloud build/test. An existing iOS18.5 Simulator can be selected with `--destination-id UDID`; it is not deleted by the script. Result dir must be new. Logs and EdgeUI.xcresult are retained on all test outcomes. The pass gate requires xcodebuild exit0 AND public xcresulttool test-results summary showing exactly one passed, zero failed, zero skipped test; missing/changed summary fields fail closed.

## Local evidence
Generator completed; 205 PBX objects, app+ui-test target, 74 declared Swift + 8 native inputs. Independent OpenStep parse/roundtrip, graph, shared scheme, plist, single @main, no CloudMain, compile memberships, native entry suppression and real press/drag source checks all passed. Python AST of three scripts passed; tree-sitter parse of new FixtureApp.swift: 0 errors. Runner PLAN ONLY exited0; no xcodebuild/xcrun/SDK/Simulator commands executed locally or remotely.

## Unverified / acceptance boundary
Xcode project loading, Swift/ObjC typecheck, linking, simulator runner/signing behavior, XCTest discovery, xcresulttool schema on the actual cloud Xcode and all gestures remain unverified. This is executable target/command wiring with fail-closed checks, not a claim that XCUITest is already connected successfully. Actual .xcresult must be reviewed before claiming a real regression pass. A test/fixture accessibility-layout failure must be diagnosed, not silently replaced with adjusted(...) or direct gesture callbacks. No production/root files were edited for this continuation.
