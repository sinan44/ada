#!/bin/zsh
# Derle, Ada.app paketini oluştur, sabit (ad-hoc) imzala.
set -e
cd "$(dirname "$0")"
# CLT çift modulemap hatası için vfs overlay (tools/vfs.json)
mkdir -p .build && swiftc -O -swift-version 5 -vfsoverlay tools/vfs.json -o .build/Ada Sources/Ada/*.swift
APP=Ada.app
rm -rf $APP && mkdir -p $APP/Contents/MacOS
cp .build/Ada $APP/Contents/MacOS/Ada
cat > $APP/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.sinan.ada</string>
<key>CFBundleName</key><string>Ada</string>
<key>CFBundleExecutable</key><string>Ada</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Ada, sesli dikte için mikrofonu yalnızca sen bastığında kullanır.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Sesli dikte cihaz üstünde yazıya çevrilir.</string>
</dict></plist>
P
codesign --force --sign "${ADA_SIGN_ID:-$(security find-identity -p codesigning | grep -q "Ada Local Signing" && echo "Ada Local Signing" || echo -)}" --identifier com.sinan.ada $APP
echo "Hazır: $PWD/$APP"
