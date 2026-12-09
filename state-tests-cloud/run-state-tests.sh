#!/bin/sh
set -eu
cd "$(dirname "$0")"
. ./build-target.sh
mkdir -p build/state-tests tmp module-cache
export TMPDIR="$PWD/tmp" CLANG_MODULE_CACHE_PATH="$PWD/module-cache"
/usr/bin/clang -target "$TARGET" -isysroot "$SDK" -O2 -c source/TPGeometry.c -o build/state-tests/TPGeometry.o
/usr/bin/swiftc -target "$TARGET" -sdk "$SDK" -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
  -module-name TwinPaneRingChecks -O -parse-as-library -whole-module-optimization \
  -import-objc-header source/TPGeometry.h \
  source/TPReferenceStyle.swift source/TPAspectRatio.swift source/TPWindowConfiguration.swift source/TPWindowPreferences.swift source/TPFloatingCurrentState.swift ui/TPSettingsModels.swift ui/TPSettingsCatalog.swift ui/TPSettingsStore.swift \
  source/TPRingWindowItem.swift source/TwinPaneRingItemProjection.swift source/TwinPaneRingIconCapture.swift \
  source/TwinPaneRingIcon.swift source/TwinPaneRingState.swift \
  source/TwinPaneRingTripleTap.swift source/TwinPaneRingTapValues.swift \
  source/TPCardHitRegion.swift ui/TPConnectedSettings.swift ui/TPSettingsRoot.swift ui/TPSettingsComponents.swift ui/TPSettingsOptionRow.swift ui/TPSettingsDock.swift \
  ui/Tests/RingOwnedChecks.swift build/state-tests/TPGeometry.o \
  -framework Foundation -framework UIKit -framework SwiftUI -framework Combine -framework CoreGraphics \
  -L"$SDK/usr/lib/swift" -Xlinker -rpath -Xlinker /usr/lib/swift -o build/state-tests/RingOwnedChecks
command -v ldid >/dev/null
ldid -S build/state-tests/RingOwnedChecks
/usr/bin/env -u DYLD_INSERT_LIBRARIES -u DYLD_LIBRARY_PATH -u DYLD_FRAMEWORK_PATH \
  ./build/state-tests/RingOwnedChecks "$PWD/build/state-tests"
/usr/bin/shasum -a 256 build/state-tests/RingOwnedChecks build/state-tests/TPGeometry.o build/state-tests/preferences.json
printf 'TWINPANE_RING_STATE_TESTS_COMPLETE\n'
