# Dependency inventory

The source archive excludes upstream libraries, headers, model binaries and audio samples. Build URLs and hashes are in prepare-kws.sh.

- [sherpa-onnx 1.12.39](https://github.com/k2-fsa/sherpa-onnx/releases/tag/v1.12.39) macOS universal static no-TTS package and C API. [Upstream license](Notices/sherpa-onnx.txt).
- [Zipformer GigaSpeech KWS 2024-01-01](https://github.com/k2-fsa/sherpa-onnx/releases/tag/kws-models). The bundled upstream model card lists Apache License 2.0. Build extracts int8 weights, tokens and vocabulary scores.
- ONNX Runtime. The linked archive contains version string 1.24.4. Included upstream [license](Notices/onnxruntime-LICENSE) and [third-party notices](Notices/onnxruntime-ThirdPartyNotices.txt) for that tag.
- Other linked archives include kaldi-native-fbank, kissfft, kaldifst, FST, FSTFar, kaldi-decoder and ssentencepiece. See Package.swift. Their exact revisions, transitive notices and redistribution terms still need review before public binary distribution.

The project license does not replace upstream terms. Review historical code and asset provenance before publication.
