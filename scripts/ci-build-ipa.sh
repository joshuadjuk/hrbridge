#!/usr/bin/env bash
# Build HRBridge.ipa tanpa signing (signing dilakukan user dengan Sideloadly/AltStore).
# Dipakai oleh GitHub Actions dan Codemagic.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodegen >/dev/null || brew install xcodegen
[ -d HRBridge.xcodeproj ] || xcodegen generate
xcodebuild -project HRBridge.xcodeproj -scheme HRBridge \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  -quiet build
rm -rf Payload HRBridge.ipa
mkdir -p Payload
cp -R build/Build/Products/Release-iphoneos/HRBridge.app Payload/
zip -qry HRBridge.ipa Payload
ls -lh HRBridge.ipa
