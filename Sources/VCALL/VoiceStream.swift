import CoreAudio
import Foundation
import VoiceTap
import CallState

/// Producer is confined to StandbyCapture.queue. The controller stops the
/// device synchronously before releasing its strong reference to this stream.
final class VoiceStream: @unchecked Sendable {
    // The 14 s SPSC queue is needed only after a valid detection. Publish
    // the immutable pointer before dispatching the hit to the main actor.
    private(set) var raw: OpaquePointer?
    private let timing: RelayTiming
    init(timing: RelayTiming = .responsive) { self.timing = timing }

    // Called only on the capture queue. Move the entire hit block once,
    // including any question samples following the last detector frame.
    private var prefix: FirstTurn? = FirstTurn()
    func discardRejectedInput() {
        if raw == nil { prefix = FirstTurn() }
    }
    func feed(_ pcm: UnsafeBufferPointer<Float>, hit: Bool, lookback: Int?) -> Bool {
        guard prefix != nil else { return !hit && append(pcm) }
        prefix?.append(pcm)
        guard hit else { return prefix?.stage == .standby }
        guard let lookback, let safeLength = prefix?.protectedLength(lookback), prefix?.trigger(lookback: safeLength) == true,
              let clip = prefix?.take() else { return false }
        guard let queue = vcStreamNew() else { return false }
        raw = queue
        prefix = nil
        let silence = [Float](repeating: 0, count: timing.padding)
        return vcAppend(queue, silence, UInt32(silence.count)) && clip.withUnsafeBufferPointer(append)
    }

    private func append(_ pcm: UnsafeBufferPointer<Float>) -> Bool {
        guard let raw else { return false }
        return vcAppend(raw, pcm.baseAddress, UInt32(pcm.count))
    }
    deinit { vcStreamFree(raw) }
}

// Constructed off the main thread, transferred once to the main actor.
// No other task sees the pointer until the verification I/O has stopped.
final class VerifiedDevice: @unchecked Sendable {
    let raw: OpaquePointer
    private var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    private var listener: AudioObjectPropertyListenerBlock?
    init?(onChange: @escaping @Sendable () -> Void) {
        guard let device = vcOpen() else { return nil }
        Thread.sleep(forTimeInterval: 0.5)
        guard vcPilot(device) else { vcClose(device); return nil }
        self.raw = device
        // A missed notification only costs one poll. The callback cannot authorize audio.
        let changed: AudioObjectPropertyListenerBlock = { _, _ in onChange() }
        if AudioObjectAddPropertyListenerBlock(vcDeviceID(raw), &address, .main, changed) == noErr {
            listener = changed
        }
    }
    deinit {
        if let listener { AudioObjectRemovePropertyListenerBlock(vcDeviceID(raw), &address, .main, listener) }
        vcClose(raw)
    }
}
