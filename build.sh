#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p Hush.app/Contents/MacOS
cp Info.plist Hush.app/Contents/
swiftc -D MENU Inputs.swift SmartPause.swift Duck.swift EQ.swift Menu.swift -o Hush.app/Contents/MacOS/Hush
codesign --force --sign - Hush.app
codesign --verify --strict Hush.app
Hush.app/Contents/MacOS/Hush --test
