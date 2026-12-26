#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p .build/kws
cd .build/kws
fetch() {
    if ! test -f "$1"; then
        curl -fLsS --retry 2 --connect-timeout 15 -o "$1.part" "$2"
        mv "$1.part" "$1"
    fi
    echo "$3  $1" | shasum -a 256 -c -
}
base=https://github.com/k2-fsa/sherpa-onnx/releases/download
fetch lib.tar.bz2 "$base/v1.12.39/sherpa-onnx-v1.12.39-osx-universal2-static-no-tts-lib.tar.bz2" 11045279d4341e54fca4352cabd37af6a6f4b469dc86c1c462d346e102494435
fetch c-api.h https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v1.12.39/sherpa-onnx/c-api/c-api.h 437b1279047877167d8fadc74a60d47f3df514d703fdac1c1b6851da9bc2fdb4
fetch model.tar.bz2 "$base/kws-models/sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01.tar.bz2" f170013b4716e41b62b9bfd809687c207cef798ef9bc6534d524e17af9b6561a
if ! test -f lib/libsherpa-onnx-c-api.a; then
    tar xjf lib.tar.bz2 --strip-components 1
fi
if ! test -f model/tokens.txt; then
    mkdir -p model
    tar xjf model.tar.bz2 -C model --strip-components 1
fi
