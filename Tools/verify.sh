#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
./build.sh
swift test
app=Delivery/$(plutil -extract CFBundleShortVersionString raw Info.plist)/VCALL.app
exe="$app/Contents/MacOS/VCALL"
plutil -lint "$app/Contents/Info.plist"
codesign --verify --strict "$app"
"$exe" --check-kws .build/kws/model/test_wavs/0.wav
"$exe" --check-turn .build/kws/model/test_wavs/0.wav 'light up'
for level in strict balanced sensitive; do
    "$exe" --recognize .build/kws/model/test_wavs/1.wav 'Direct Consequence' "$level"
    for phrase in "Hello World" "Hey Chat"; do
        result=$("$exe" --recognize .build/kws/model/test_wavs/1.wav "$phrase" "$level" || test "$?" = 1)
        test "$result" = miss
    done
done
"$exe" --render .build
echo 'Offline verification passed'
