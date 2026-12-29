import Foundation

// Compile together with the revision's FirstTurn.swift (before its WakeMode extension).
@main enum BufferBench {
    static func main() {
        let pcm = (0..<512).map { Float($0) / 1024 }
        for _ in 0..<7 {
            var ring = FirstTurn()
            let start = clock()
            for _ in 0..<30000 { pcm.withUnsafeBufferPointer { ring.append($0) } }
            let elapsed = Double(clock() - start) * 1000 / Double(CLOCKS_PER_SEC)
            precondition(ring.trigger(lookback: 38400))
            let audio = ring.take()!
            print(elapsed, audio.count, audio.reduce(0,+))
        }
    }
}
