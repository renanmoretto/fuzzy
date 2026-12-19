#!/bin/zsh
set -e
cd "$(dirname "$0")"
swift build -c release
APP=Fuzzy.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS
cp .build/release/Fuzzy $APP/Contents/MacOS/Fuzzy
mkdir -p $APP/Contents/Resources/templates
cp templates/*.json $APP/Contents/Resources/templates/
echo "bundled $(ls $APP/Contents/Resources/templates | wc -l | tr -d ' ') templates"
cat > $APP/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Fuzzy</string>
    <key>CFBundleIdentifier</key><string>local.fuzzy</string>
    <key>CFBundleName</key><string>Fuzzy</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSMicrophoneUsageDescription</key><string>Fuzzy needs your audio interface input to process your guitar.</string>
    <key>NSAudioCaptureUsageDescription</key><string>Include audio from other Mac apps, such as a backing track, in your guitar recording.</string>
</dict>
</plist>
PLIST
codesign --force --sign - $APP
echo "built $(pwd)/$APP"
