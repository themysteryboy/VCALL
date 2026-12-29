#!/bin/zsh
set -eu
cd "${0:A:h}/../.."
lab=.build/tap/TapLab.app/Contents/MacOS/TapLab
if [[ ! -x "$lab" || Labs/Tap/TapLab.m -nt "$lab" || Labs/Tap/build.sh -nt "$lab" ]]; then
    sh Labs/Tap/build.sh
fi
echo '静音测试 v2，最多三分钟。只在 ChatGPT 中选择 VCALL Lab (synthetic only)，启动 Voice 约 8 秒后结束，选回原麦克风，再按回车。'
exec "$lab" hold
