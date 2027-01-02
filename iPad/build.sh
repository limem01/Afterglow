#!/bin/bash
# Builds the iPad app for the simulator into ../build/pad. Needs Xcode and xcodegen (brew install xcodegen).
set -euo pipefail
cd "$(dirname "$0")"; xcodegen -q
xcodebuild -project AfterglowPad.xcodeproj -scheme AfterglowPad -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath ../build/pad -quiet ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build
echo "Built $(cd .. && pwd)/build/pad/Build/Products/Debug-iphonesimulator/Afterglow.app"
