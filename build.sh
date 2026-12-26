#!/bin/sh
set -eu
cd "$(dirname "$0")"
./prepare-kws.sh
swift build -c release
bin=$(swift build -c release --show-bin-path)
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
app="$PWD/Delivery/$version/VCALL.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
install -m 755 "$bin/VCALL" "$app/Contents/MacOS/VCALL"
strip -S -x "$app/Contents/MacOS/VCALL"
resources="$app/Contents/Resources/KWS"
mkdir -p "$resources"
python3 Tools/vocabulary.py "$resources/scores.txt"
cp Tools/VCALL.icns "$app/Contents/Resources/"
mkdir -p "$app/Contents/Resources/Notices"
cp Notices/* "$app/Contents/Resources/Notices/"
sed "s@(Notices/@(@g" THIRD_PARTY.md > "$app/Contents/Resources/Notices/THIRD_PARTY.md"
cp .build/kws/model/tokens.txt .build/kws/model/README.md "$resources/"
for part in encoder decoder joiner; do
    cp ".build/kws/model/$part-epoch-12-avg-2-chunk-16-left-64.int8.onnx" "$resources/$part.onnx"
done
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
