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
    public init() {}

    public mutating func step(rms: Float) -> Step {
        // The minimum over adjacent half-second blocks follows a steady fan
        // without letting a single loud word raise the threshold.
        // Seed only at startup. A low steady noise floor used to open the
        // decoder for ~1.35 s before the first minimum was available.
        if cold {
            cold = false
            if rms < 0.001 { floor = rms }
        }
        minimum = min(minimum, rms)
        frames += 1
        if frames == 50 {
            floor = min(previous, minimum)
            previous = minimum
            minimum = .infinity
            frames = 0
        }
        let threshold = min(0.004, max(0.00025, floor * 1.7))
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
