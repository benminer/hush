#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p Hush.app/Contents/MacOS
cp Info.plist Hush.app/Contents/
mkdir -p Hush.app/Contents/Resources
cp Hush.icns Hush.app/Contents/Resources/
swiftc -target "$(uname -m)-apple-macosx$(plutil -extract LSMinimumSystemVersion raw Info.plist)" -D MENU Beta.swift Output.swift Inputs.swift PlaybackSession.swift Relay.swift lab/Route.swift lab/Playback.swift lab/Dynamics.swift lab/VoiceEQ.swift SmartPause.swift Duck.swift EQ.swift HardCut.swift Menu.swift -o Hush.app/Contents/MacOS/Hush
codesign --force --sign - Hush.app
codesign --verify --strict Hush.app
Hush.app/Contents/MacOS/Hush --test
