#!/bin/zsh
set -eu
cd "${0:A:h}"
app=HushMeter.app/Contents
mkdir -p "$app/MacOS"
cat > "$app/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.ben.HushMeter</string>
<key>CFBundleExecutable</key><string>HushMeter</string>
<key>CFBundleName</key><string>Hush Meter</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>NSAudioCaptureUsageDescription</key><string>Measure or relay the selected app's playback level for a short test. No audio is saved.</string>
</dict></plist>
PLIST
swiftc ../Beta.swift ../Inputs.swift ../PlaybackSession.swift ../Relay.swift Route.swift Playback.swift Dynamics.swift VoiceEQ.swift main.swift -o "$app/MacOS/HushMeter"
codesign -s - -f HushMeter.app
codesign --verify --strict HushMeter.app
"$app/MacOS/HushMeter" --test
