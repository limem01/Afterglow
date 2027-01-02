import Foundation
import os

struct Levels { var bass: Float = 0, loud: Float = 0, high: Float = 0 }

/// Turns sound into a few numbers: how strong the bass is, how loud it is, and where the beat falls. Samples are dropped at once.
/// `open`, `feed` and `newSong` belong on one audio queue; everything else may be read from anywhere.
final class Ear {
    private struct State {
        var levels = Levels(), tempo = Tempo()
        var lowPass: Float = 0, lowPass2: Float = 0, bright: Float = 0
        var peaks = SIMD3<Float>(repeating: 0.02), lastSound = Date.distantPast
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private var tracker: BeatTracker?, rate: Float = 48000

    var levels: Levels { state.withLock { $0.levels } }
    var tempo: Tempo { state.withLock { $0.tempo } }
    /// Seconds since there was any sound.
    var quiet: Double { state.withLock { Date().timeIntervalSince($0.lastSound) } }
    func open(rate r: Double) { rate = Float(r); tracker = BeatTracker(rate: r) }
    func newSong() { tracker?.reset(); state.withLock { $0.tempo.confidence = 0 } }
    func rest() { state.withLock { $0.levels = Levels(); $0.tempo.confidence = 0 } }

    func feed(_ x: UnsafeBufferPointer<Float>, time: Double) {
        guard x.count > 0 else { return }
        tracker?.feed(x, time: time)
        let tempo = tracker?.tempo ?? Tempo(), rate = rate
        state.withLockUnchecked { s in
            s.tempo = tempo
            let kLow = 1 - exp(-2 * Float.pi * 130 / rate)
            let kHigh = 1 - exp(-2 * Float.pi * 5000 / rate)
            var sum = SIMD3<Float>.zero
            for v in x {
                s.lowPass += kLow * (v - s.lowPass); s.lowPass2 += kLow * (s.lowPass - s.lowPass2)
                s.bright += kHigh * (v - s.bright); let h = v - s.bright
                sum += SIMD3(s.lowPass2 * s.lowPass2, v * v, h * h)
            }
            let rms = (sum / Float(x.count)).squareRoot(), dt = Float(x.count) / rate
            if rms.y > 0.0005 { s.lastSound = Date() }
            // Track recent loudness so quiet and loud songs move the lights equally.
            s.peaks = pointwiseMax(pointwiseMax(rms, s.peaks * exp(-dt / 8)), SIMD3(repeating: 0.002))
            let n = rms / s.peaks
            s.levels.bass += (n.x - s.levels.bass) * (1 - exp(-dt / (n.x > s.levels.bass ? 0.025 : 0.18)))
            s.levels.high += (n.z - s.levels.high) * (1 - exp(-dt / (n.z > s.levels.high ? 0.02 : 0.15)))
            s.levels.loud += (n.y - s.levels.loud) * (1 - exp(-dt / 0.3))
        }
    }
}
