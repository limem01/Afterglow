// Ten simulated minutes of music: the edge must keep changing moves, and nothing may jump or break.
var d = Director(), u = Uniforms(), beat = 0.0, wrong = 0, last: Float = 0, seen = Set<Int>()
let dt: Float = 1 / 120
for i in 0..<(600 * 120) {
    beat += Double(dt) * 2
    u.energy = (i / 2400) % 2 == 0 ? 0.3 : 0.9; u.pulse = Float(1 - beat.truncatingRemainder(dividingBy: 1)); u.bass = u.pulse
    d.update(&u, dt: dt, beat: Int(beat) % 1024, seconds: 0.5, live: i % 9000 > 300, punch: 0.7)
    seen.insert(Int(u.edgeA)); let step = abs(u.edgePos - last); last = u.edgePos
    if i > 0, step > 0.01, step < 60 { wrong += 1 }
    if !u.flow.isFinite || !u.edgePos.isFinite { wrong += 1 }
}
let ok = wrong == 0 && seen.count == 4 && d.log.count > 30
print(ok ? "ok  " : "FAIL", "edge moves: \(d.log.count) changes, kinds seen \(seen.sorted()), jumps \(wrong)")
if !ok { fatalError() }
