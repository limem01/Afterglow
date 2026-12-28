import Accelerate
import Foundation

/// Where the beat is: beats fall at `anchor + n * period`, in host-clock seconds.
struct Tempo { var period = 0.5, anchor = 0.0, confidence = 0.0 }

/// Finds the tempo and beat positions of whatever is playing.
/// Onsets (sudden rises across the spectrum) are collected for a few seconds, the spacing that repeats
/// best gives the tempo, and a comb of beats laid over the recent onsets gives the position.
final class BeatTracker {
    private let hop = 512, size = 1024, history = 768, bands = 24
    private let fft: vDSP.FFT<DSPSplitComplex>, window: [Float]
    private var rate: Double, pending: [Float] = [], pendingTime = 0.0
    private var previous: [Float], onsets: [Float] = [], lastFrame = 0.0, sinceEstimate = 0
    private var edges: [Int] = []
    private(set) var tempo = Tempo()

    init(rate: Double) {
        self.rate = rate
        fft = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 1024, isHalfWindow: false)
        previous = [Float](repeating: 0, count: 24)
        for i in 0...bands { edges.append(max(i + 1, Int(40 * pow(14000 / 40, Double(i) / Double(bands)) / rate * 1024))) }
        for i in 1...bands where edges[i] <= edges[i - 1] { edges[i] = edges[i - 1] + 1 }
    }
    func reset() { onsets = []; pending = []; tempo = Tempo(); sinceEstimate = 0; previous = previous.map { _ in 0 } }

    /// `time` is the host-clock second of the first sample.
    func feed(_ x: UnsafeBufferPointer<Float>, time: Double) {
        if pending.isEmpty { pendingTime = time }
        else if abs(pendingTime + Double(pending.count) / rate - time) > 0.03 { onsets = []; pending = []; pendingTime = time }   // a gap in the audio
        pending.append(contentsOf: x)
        var start = 0
        while pending.count - start >= size {
            analyse(start)
            // An onset shows up most strongly once it is in the middle of the window.
            lastFrame = pendingTime + Double(start + size / 2) / rate
            start += hop
            sinceEstimate += 1
            if sinceEstimate >= 32, onsets.count > 280 { sinceEstimate = 0; estimate() }
        }
        if start > 0 { pending.removeFirst(start); pendingTime += Double(start) / rate }
    }

    private func analyse(_ start: Int) {
        var re = [Float](repeating: 0, count: size / 2), im = re, mag = re
        let frame = vDSP.multiply(pending[start..<start + size], window)
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
            var s = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
            frame.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &s, 1, vDSP_Length(size / 2)) }
            fft.forward(input: s, output: &s)
            vDSP.squareMagnitudes(s, result: &mag)
        } }
        var flux: Float = 0
        for b in 0..<bands {
            let lo = edges[b], hi = min(edges[b + 1], size / 2)
            guard hi > lo else { continue }
            var e: Float = 0
            for k in lo..<hi { e += mag[k] }
            let v = log10(1e-3 + e / Float(hi - lo))
            // Kick drums carry the beat in most music, so low bands count more.
            flux += max(0, v - previous[b]) * (b < 6 ? 2.2 : 1)
            previous[b] = v
        }
        onsets.append(flux)
        if onsets.count > history { onsets.removeFirst(onsets.count - history) }
    }

    private func estimate() {
        let n = onsets.count, fps = rate / Double(hop)
        // Remove the slow trend so only peaks remain.
        var o = [Float](repeating: 0, count: n), sum: Float = 0
        let half = 20
        for i in 0..<min(half, n) { sum += onsets[i] }
        for i in 0..<n {
            if i + half < n { sum += onsets[i + half] }
            if i - half - 1 >= 0 { sum -= onsets[i - half - 1] }
            o[i] = max(0, onsets[i] - sum / Float(min(n - 1, i + half) - max(0, i - half) + 1))
        }
        let top = min(n - 60, Int(fps * 60 / 55 * 4) + 4)
        var ac = [Float](repeating: 0, count: top + 1)
        o.withUnsafeBufferPointer { p in
            for l in 0...top { vDSP_dotpr(p.baseAddress!, 1, p.baseAddress! + l, 1, &ac[l], vDSP_Length(n - l)); ac[l] /= Float(n - l) }
        }
        guard ac[0] > 1e-6 else { tempo.confidence *= 0.7; return }
        func at(_ x: Double) -> Double {
            let i = Int(x); guard i >= 0, i < top else { return 0 }
            return Double(ac[i]) + (Double(ac[i + 1]) - Double(ac[i])) * (x - Double(i))
        }
        let held = tempo.confidence > 0.15 ? tempo.period * fps : 0
        var best = 0.0, lag = 0.0
        for l in stride(from: fps * 60 / 185, through: fps * 60 / 62, by: 0.25) {
            var s = at(l) + 0.6 * at(2 * l) + 0.3 * at(3 * l) + 0.4 * at(4 * l)
            s *= exp(-0.5 * pow(log2(60 * fps / l / 115) / 0.75, 2))
            if held > 0, abs(l - held) < held * 0.04 { s *= 1.3 }     // do not hop between equally good tempos
            if s > best { best = s; lag = l }
        }
        guard best > 0 else { return }
        // Four beats apart gives four times finer tempo.
        var fine = lag, peak = -1.0
        for l in stride(from: lag * 0.97, through: lag * 1.03, by: 0.02) { let s = at(4 * l) + at(2 * l); if s > peak { peak = s; fine = l } }

        func onset(_ x: Double) -> Double {
            let i = Int(x); guard i >= 0, i + 1 < n else { return 0 }
            return Double(o[i]) + (Double(o[i + 1]) - Double(o[i])) * (x - Double(i))
        }
        let end = Double(n - 1)
        let expected: Double? = held > 0 ? (lastFrame - tempo.anchor) * fps / fine : nil
        var bestPhase = 0.0, bestSum = -1.0, total = 0.0, count = 0.0
        for back in stride(from: 0.0, to: fine, by: 0.25) {
            var s = 0.0, w = 1.0, x = end - back
            while x > 1 { s += w * (onset(x) + 0.5 * onset(x - 1) + 0.5 * onset(x + 1)); w *= 0.93; x -= fine }
            total += s; count += 1
            if let expected {
                var d = expected - back / fine; d -= d.rounded()
                if abs(d) < 0.12 { s *= 1.25 }
            }
            if s > bestSum { bestSum = s; bestPhase = back }
        }
        let contrast = min(1, max(0, (bestSum / max(total / count, 1e-9) - 1.3) / 1.8))
        let periodic = min(1, max(0, (at(lag) / Double(ac[0]) - 0.08) / 0.3))
        let c = (contrast * periodic).squareRoot()
        tempo = Tempo(period: fine / fps, anchor: lastFrame - bestPhase / fps, confidence: tempo.confidence + (c - tempo.confidence) * 0.5)
    }
}

/// The one clock everything on screen moves to. It only ever glides: corrections bend its speed, never its position.
struct BeatClock {
    private(set) var beat = 0.0, rate = 2.0, trust = 0.0

    mutating func advance(to now: Double, dt: Double, tempo: Tempo) {
        trust += ((tempo.confidence > 0.25 ? 1 : 0) - trust) * (1 - exp(-dt / 0.8))
        guard tempo.confidence > 0.1 else { beat += rate * dt; wrap(); return }
        rate += (1 / tempo.period - rate) * (1 - exp(-dt / 0.25))
        var error = (now - tempo.anchor) / tempo.period - beat
        error -= error.rounded()
        let pull = error * (1 - exp(-dt / 0.3))
        beat += max(rate * dt * 0.25, min(rate * dt * 1.75, rate * dt + pull))
        wrap()
    }
    // Every motion repeats within 1024 beats, so wrapping here is invisible.
    private mutating func wrap() { if beat >= 1024 { beat -= 1024 } }

    /// 1 exactly on the beat, easing down after it and rising just before the next. No jumps.
    var pulse: Double {
        let f = beat - floor(beat), fall = pow(1 - f, 2.4), r = max(0, min(1, (f - 0.76) / 0.24)), rise = r * r * (3 - 2 * r)
        return fall + rise * (1 - fall)
    }
}
