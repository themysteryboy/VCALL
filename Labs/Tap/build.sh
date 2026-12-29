#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
app=.build/tap/TapLab.app
mkdir -p "$app/Contents/MacOS"
cp Labs/Tap/Info.plist "$app/Contents/Info.plist"
xcrun clang -fobjc-arc -fblocks -Wall -O2 -framework AppKit -framework Foundation -framework CoreAudio -framework AVFoundation -framework CoreMedia -DVCALL_SYNTHETIC_TEST -ISources/VoiceTap/include Sources/VoiceTap/Device.m Sources/VoiceTap/Stream.c Labs/Tap/TapLab.m -o "$app/Contents/MacOS/TapLab"
codesign -s - -f "$app"
