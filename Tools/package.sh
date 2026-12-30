#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
unset VCALL_PRACTICE_ONLY
./Tools/verify.sh
version=$(plutil -extract VCALLRelease raw Info.plist)
base="VCALL-$version"
out="Delivery/$version"
export COPYFILE_DISABLE=1
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/image"
ditto --norsrc "$out/VCALL.app" "$stage/image/VCALL.app"
ln -s /Applications "$stage/image/Applications"
codesign --verify --deep --strict "$stage/image/VCALL.app"
image="$base-$(uname -m).dmg"
hdiutil create -quiet -srcfolder "$stage/image" -volname "VCALL $version" -format UDZO "$stage/$image"
hdiutil verify -quiet "$stage/$image"
zip -q "$stage/$base-source.zip" LICENSE .gitignore .github/workflows/mac.yml .github/ISSUE_TEMPLATE/*.md Info.plist Package.swift build.sh prepare-kws.sh README.md README.zh-CN.md PERFORMANCE.md THIRD_PARTY.md CHANGELOG.md PRIVACY.md CONTRIBUTING.md Assets/*.png Assets/*.gif Assets/*.svg Notices/* Tools/*.py Tools/*.swift Tools/*.c Tools/*.sh Tools/VCALL.icns Sources/*/*.swift Sources/CSherpa/module.modulemap Sources/VoiceTap/*.m Sources/VoiceTap/*.c Sources/VoiceTap/include/*.h Tests/*/*.swift Labs/Tap/*.py Labs/Tap/*.m Labs/Tap/*.command Labs/Tap/*.sh Labs/Tap/*.plist Labs/Tap/README.md
mv "$stage/$image" "$stage/$base-source.zip" "$out/"
cd "$out"
shasum -a 256 "$image" "$base-source.zip" > SHA256SUMS
shasum -a 256 -c SHA256SUMS
