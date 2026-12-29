#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
unset VCALL_PRACTICE_ONLY
./Tools/verify.sh
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
base="VCALL-$version-beta"
out="Delivery/$version"
export COPYFILE_DISABLE=1
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto -c -k --norsrc --keepParent "$out/VCALL.app" "$stage/$base-macOS-$(uname -m).zip"
zip -q "$stage/$base-source.zip" LICENSE .gitignore .github/workflows/mac.yml .github/ISSUE_TEMPLATE/*.md Info.plist Package.swift build.sh prepare-kws.sh README.md README.zh-CN.md PERFORMANCE.md THIRD_PARTY.md CHANGELOG.md PRIVACY.md CONTRIBUTING.md Assets/*.png Assets/*.gif Assets/*.svg Notices/* Tools/*.py Tools/*.swift Tools/*.c Tools/*.sh Tools/VCALL.icns Sources/*/*.swift Sources/CSherpa/module.modulemap Sources/VoiceTap/*.m Sources/VoiceTap/*.c Sources/VoiceTap/include/*.h Tests/*/*.swift
mv "$stage"/*.zip "$out/"
cd "$out"
shasum -a 256 "$base"-*.zip > SHA256SUMS
shasum -a 256 -c SHA256SUMS
