import Foundation
import AVFoundation
#if compiler(>=6.2)
import Speech
#endif

enum LocalTranscript {
    enum Failure: Error { case unavailable, empty }
    static func recognize(_ samples: [Float]) async throws -> String {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            guard SpeechTranscriber.isAvailable,
                  let locale = await SpeechTranscriber.installedLocales.first(where: { $0.identifier == "en_US" }),
                  let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000,
                                             channels: 1, interleaved: false),
                  let audio = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(samples.count)),
                  let out = audio.int16ChannelData?[0] else { throw Failure.unavailable }
            audio.frameLength = audio.frameCapacity
            for (i, sample) in samples.enumerated() {
                out[i] = sample.isFinite ? Int16(max(-1, min(1, sample)) * 32767) : 0
            }
            let module = SpeechTranscriber(locale: locale, preset: .transcription)
            let analyzer = SpeechAnalyzer(modules: [module])
            let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
            input.yield(AnalyzerInput(buffer: audio))
            input.finish()
            try Task.checkCancellation()
            if let end = try await analyzer.analyzeSequence(stream) {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
                throw Failure.empty
            }
            var text = ""
            for try await segment in module.results where segment.isFinal {
                text += String(segment.text.characters)
            }
            let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !result.isEmpty else { throw Failure.empty }
            return result
        }
        #endif
        throw Failure.unavailable
    }
}
