import Foundation
// Feeds drum patterns with known beats through the tracker and the on-screen clock. Optional argument: raw 48 kHz mono float file.
let rate = 48000.0
func song(_ bpm: Double, _ seconds: Double, offset: Double, noise: Float) -> [Float] {
    var x = [Float](repeating: 0, count: Int(seconds * rate)), g = SystemRandomNumberGenerator()
    for i in x.indices { x[i] = Float.random(in: -noise...noise, using: &g) + 0.05 * sin(Float(i) * 0.0288) + 0.04 * sin(Float(i) * 0.0432) }
    let p = 60 / bpm
    func hit(_ t: Double, _ f: (Double) -> Double) { let s = Int(t * rate); for i in 0..<9000 where s + i >= 0 && s + i < x.count { x[s + i] += Float(f(Double(i) / rate)) } }
    var k = 0
    while Double(k) * p / 2 + offset < seconds {
        let t = Double(k) * p / 2 + offset
        if k % 2 == 0 { hit(t) { 0.7 * sin(2 * .pi * (50 * $0 + 3 * (1 - exp(-$0 * 40)))) * exp(-$0 * 18) } }
        if k % 4 == 2 { hit(t) { 0.35 * Double.random(in: -1...1) * exp(-$0 * 25) } }
        hit(t) { 0.1 * Double.random(in: -1...1) * exp(-$0 * 90) }
        k += 1
    }
    return x
}
func play(_ x: [Float], check: (Double, BeatClock, Tempo) -> Void) {
    let tr = BeatTracker(rate: rate); var clock = BeatClock(), i = 0
    x.withUnsafeBufferPointer { b in
        while i + 512 <= b.count {
            tr.feed(UnsafeBufferPointer(rebasing: b[i..<i + 512]), time: 100 + Double(i) / rate)
            i += 512
            let now = Double(i) / rate
            clock.advance(to: 100 + now, dt: 512 / rate, tempo: tr.tempo); check(now, clock, tr.tempo)
        }
    }
}
if CommandLine.arguments.count > 1 {
    let d = try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])), x = d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    var next = 3.0
    play(x) { t, _, m in if t > next { next += 1.5; print(String(format: "  %.1fs %.1f BPM confidence %.2f", t, 60 / m.period, m.confidence)) } }
    exit(0)
}
var bad = 0
for (bpm, noise) in [(78.0, Float(0.02)), (92, 0.05), (100, 0.02), (124, 0.05), (140, 0.03), (128, 0.12)] {
    var errors: [Double] = [], last = 0.0, tempo = Tempo(), step = 0.0, back = 0, locked = 0.0
    play(song(bpm, 24, offset: 0.137, noise: noise)) { t, c, m in
        let d = c.beat - last; if d < 0 { back += 1 }; step = max(step, d / (512 / rate) * 60 / bpm); last = c.beat; tempo = m
        if locked == 0, m.confidence > 0.25 { locked = t }
        if t > 10 { var e = c.beat - (t - 0.137) * bpm / 60; e -= e.rounded(); errors.append(e * 60 / bpm * 1000) }
    }
    let mean = errors.reduce(0, +) / Double(errors.count), worst = errors.map(abs).max()!
    let ok = abs(60 / tempo.period - bpm) < 1 && worst < 45 && back == 0 && tempo.confidence > 0.25
    if !ok { bad += 1 }
    print(ok ? "ok  " : "FAIL", "true \(bpm) found", String(format: "%.2f  offset mean %.1f ms worst %.1f ms  locked after %.1f s  confidence %.2f  fastest %.2fx  reversals %d", 60 / tempo.period, mean, worst, locked, tempo.confidence, step, back))
}
exit(bad == 0 ? 0 : 1)
