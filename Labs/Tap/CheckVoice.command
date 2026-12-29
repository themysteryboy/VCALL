#!/bin/zsh
set -eu
cd "${0:A:h}/../.."
lab=.build/tap/TapLab.app/Contents/MacOS/TapLab
if [[ ! -x "$lab" || Labs/Tap/TapLab.m -nt "$lab" || Labs/Tap/build.sh -nt "$lab" ]]; then
    sh Labs/Tap/build.sh
fi
umask 077
marker=$(mktemp "${TMPDIR:-/tmp}/vcall-marker.XXXXXXXX")
trap 'unlink "$marker"' EXIT
python3 Labs/Tap/fixture.py "$marker" --marker
echo '请在 ChatGPT 选 VCALL Lab (synthetic only)，接通 Voice，保持安静。'
echo '测试设备公开可见。仅发送合成短句，不读取麦克风。若本机扬声器也响了，请注明。'
"$lab" voice "$marker"
