#!/usr/bin/env bash
# Tests ArcadeShell, then type-checks the app against the Mac Catalyst
# interfaces in the macOS SDK. Works with only the Xcode Command Line Tools; the
# real iOS build is `npm run ios:build-sim` and .github/workflows/ios.yml.
set -euo pipefail

IOS="$(cd "$(dirname "$0")/.." && pwd)"
DEVELOPER="$(xcode-select -p)"

# 1. Unit tests. The Command Line Tools ship Swift Testing, but `swift test`
#    doesn't look where they keep it. Xcode needs no help.
FLAGS=()
TESTING="$DEVELOPER/Library/Developer"
if [ -d "$TESTING/Frameworks/Testing.framework" ]; then
  FLAGS=(-Xswiftc -F -Xswiftc "$TESTING/Frameworks"
    -Xlinker -rpath -Xlinker "$TESTING/Frameworks"
    -Xlinker -rpath -Xlinker "$TESTING/usr/lib")
fi
(cd "$IOS/Packages/ArcadeShell" && swift test ${FLAGS[@]+"${FLAGS[@]}"})

# 2. The app.
SDK="$(xcrun --sdk macosx --show-sdk-path)"
FRAMEWORKS="$SDK/System/iOSSupport/System/Library/Frameworks"
CATALYST=(-target arm64-apple-ios17.0-macabi -sdk "$SDK" -Fsystem "$FRAMEWORKS")
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ ! -d "$FRAMEWORKS/UIKit.framework" ]; then
  echo "This SDK has no Mac Catalyst UIKit; install Xcode and use 'npm run ios:build-sim' instead." >&2
  exit 1
fi

swiftc -emit-module -module-name ArcadeShell "${CATALYST[@]}" -swift-version 6 \
  -emit-module-path "$WORK/ArcadeShell.swiftmodule" "$IOS"/Packages/ArcadeShell/Sources/ArcadeShell/*.swift

# SwiftUI's `@State` is a macro whose plugin ships only with Xcode, so swap in
# the property wrapper it expands to.
mkdir "$WORK/App"
for file in "$IOS"/App/*.swift; do
  sed 's/@State /@CheckState /g' "$file" > "$WORK/App/$(basename "$file")"
done
printf 'import SwiftUI\ntypealias CheckState = SwiftUI.State\n' > "$WORK/App/CheckState.swift"

(cd "$WORK" && swiftc -typecheck -module-name Arcade "${CATALYST[@]}" -I "$WORK" \
  -swift-version 6 -warnings-as-errors App/*.swift)
echo "App type-checks against Mac Catalyst (iOS 17 API)."
