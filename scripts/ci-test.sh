#!/usr/bin/env bash
# Generate project (XcodeGen) lalu jalankan unit test di simulator iPhone.
# Dipakai oleh GitHub Actions dan Codemagic.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
UDID=$(./scripts/pick-simulator.sh)
xcodebuild test -project HRBridge.xcodeproj -scheme HRBridge \
  -destination "id=$UDID" \
  CODE_SIGNING_ALLOWED=NO -quiet
