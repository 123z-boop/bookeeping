#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p delivery .cache/device temp
swift scripts/generate-icon.swift
xcodegen generate
xcodebuild -project Yubai.xcodeproj -scheme Yubai -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$ROOT/.cache/device" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build \
  > "$ROOT/delivery/device-build.log" 2>&1 || { tail -100 "$ROOT/delivery/device-build.log"; exit 1; }
APP="$ROOT/.cache/device/Build/Products/Release-iphoneos/Yubai.app"
test -f "$APP/Yubai"
test -f "$APP/PlugIns/YubaiWidget.appex/YubaiWidget"
mkdir -p "$ROOT/delivery/Payload"
ditto "$APP" "$ROOT/delivery/Payload/Yubai.app"
cd "$ROOT/delivery"
/usr/bin/zip -qry '余白记账.ipa' Payload
cd "$ROOT"
python3 scripts/verify-ipa.py "$ROOT/delivery/余白记账.ipa"
cp Config/App.entitlements delivery/App.entitlements
cp Config/Widget.entitlements delivery/Widget.entitlements
cp docs/USER_GUIDE.md delivery/使用指南.md
cp docs/SIGNING.md delivery/签名说明.md
cp App/Assets.xcassets/AppIcon.appiconset/AppIcon.png delivery/AppIcon.png
shasum -a 256 delivery/余白记账.ipa > delivery/SHA256.txt
echo 'IPA package created.'
