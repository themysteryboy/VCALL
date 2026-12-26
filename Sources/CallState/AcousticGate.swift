/// Per-input decisions for 10 ms mono frames. No speech or identity classification.
public struct AcousticGate {
    public enum Step { case keep, open, feed, checkEnd, close }
    private var floor: Float = 0.00015
    private var minimum: Float = .infinity
    private var previous: Float = .infinity
    private var frames = 0
    private var age = 0
    private var quiet = 0
    private var tried = false
    private var peak: Float = 0
    public init() {}

    public mutating func step(rms: Float) -> Step {
        // The minimum over adjacent half-second blocks follows a steady fan
        // without letting a single loud word raise the threshold.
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
        if !tried, quiet == 10, (40...200).contains(age), peak >= threshold * 6 {
            tried = true
            return .checkEnd
        }
        return .feed
    }
}
