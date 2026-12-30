/// Per-input decisions for 10 ms mono frames. No speech or identity classification.
public struct AcousticGate {
    public enum Step { case keep, open, feed, preview, checkEnd, close }
    private var floor: Float = 0.00015
    private var cold = true
    private var minimum: Float = .infinity
    private var previous: Float = .infinity
    private var frames = 0
    private var age = 0
    private var quiet = 0
    private var endpoint = 8
    private var previewed = false
    private var tried = false
    private var peak: Float = 0
    private let tuning: PersonalTuning?
    public init(tuning: PersonalTuning? = nil) {
        self.tuning = tuning?.valid == true ? tuning : nil
    }
    public var peakLevel: Float { peak }
    public var settled: Bool { age == 0 && !cold }
    private var blockPeak: Float = 0
    private var steadyLimit: Float = 0.004

    // Only review sustained speech once. Never extend a quiet endpoint.
    public var runningPhrase: Bool { age == (tuning?.reviewFrame ?? 130) && quiet == 0 && peak > 0.005 }
    public var recoveryPoint: Bool {
        age < 201 && age - quiet >= 40 && quiet == 12 && tried
    }

    public mutating func step(rms: Float) -> Step {
        // The minimum over adjacent half-second blocks follows a steady fan
        // without letting a single loud word raise the threshold.
        // Seed only at startup. A low steady noise floor used to open the
        // decoder for ~1.35 s before the first minimum was available.
        if cold {
            cold = false
            if rms < 0.004 { floor = rms }
        }
        minimum = min(minimum, rms)
        blockPeak = max(blockPeak, rms)
        frames += 1
        if frames == 50 {
            floor = min(previous, minimum)
            // Higher floors are safe only after two consecutive, stable
            // half-seconds. Speech dynamics immediately reopen the detector.
            if floor >= 0.003, floor <= 0.01, blockPeak < floor * 1.28, previous.isFinite {
                steadyLimit = min(0.012, floor * 1.35)
            } else { steadyLimit = 0.004 }
            blockPeak = 0
            previous = minimum
            minimum = .infinity
            frames = 0
        }
        let threshold = min(steadyLimit, max(tuning?.onsetFloor ?? 0.00025, floor * 1.7))
        if rms < floor { floor = rms }
        if age == 0 {
            guard rms >= threshold else { return .keep }
            age = 1
            quiet = 0
            peak = rms
            // Freeze this decision at onset so changing noise cannot skip the check.
            endpoint = floor < 0.00015 ? 6 : 8
            previewed = false
            tried = false
            return .open
        }
        age = min(201, age + 1)
        peak = max(peak, rms)
        quiet = rms < threshold ? quiet + 1 : 0
        if quiet >= 85 {
            age = 0
            return .close
        }
        if !tried, !previewed, endpoint == 6, quiet == 3,
           (30...190).contains(age - quiet), peak >= threshold * 6 {
            previewed = true
            return .preview
        }
        if !tried, quiet == endpoint, (30...190).contains(age - quiet), peak >= threshold * 6 {
            tried = true
            return .checkEnd
        }
        return .feed
    }
}
