import simd
import Foundation

/// Leads the lights. Every beat steps to a new side of the album: a colour blooms there behind the cover and the
/// edge of the screen answers on the same side. Every few bars the edge changes its move, so it never settles into a loop.
struct Director {
    enum Move: Int, CaseIterable { case chase, ribbon, step, tide }
    private var u = Uniforms()
    private var clock = Double.random(in: 0...500), offsets = (0..<4).map { _ in Double.random(in: 0...900) }
    private var lastBeat = -1, beats = 0, length = 16, kick = 0
    private var angle = Float.random(in: 0...6.28), stride: Float = 1.2
    private var direction: Float = 1, aim: Float = 1, speed: Float = 0.10, speedAim: Float = 0.10
    private var fade: Float = 0, short: Float = 0.5, long: Float = 0.5
    var tour = false
    /// The user's choices: how fast things move, how hard beats hit, and one edge move to keep (nil changes them by itself).
    var pace: Float = 1, strength: Float = 1, only: Move?
    private(set) var log: [String] = []

    init() { u.hue = .random(in: 0...1); u.edgePos = .random(in: 0...1) }

    /// Smooth wandering between 0 and 1 that does not repeat.
    private func wander(_ i: Int, _ rate: Double) -> Float {
        func h(_ n: Double) -> Double { let x = sin(n * 127.1 + Double(i) * 311.7) * 43758.5453; return x - floor(x) }
        let t = clock * rate + offsets[i], n = floor(t), f = t - n
        return Float(h(n) + (h(n + 1) - h(n)) * f * f * f * (f * (f * 6 - 15) + 10))
    }

    mutating func update(_ out: inout Uniforms, dt: Float, beat: Int, seconds: Double, live: Bool, punch: Float) {
        let t = dt * pace
        let e = out.energy, pulse = out.pulse, bass = out.bass
        clock += Double(t) * (live ? 1 : 0.3)
        u.flow += t * (0.05 + (live ? 0.10 * e + 0.22 * pulse : 0))
        u.hue += t * (0.004 + 0.008 * pulse)
        u.mood = [wander(0, 0.09), wander(1, 0.07), wander(2, 0.05), wander(3, 0.04)]
        direction += (aim - direction) * (1 - exp(-dt / 0.7)); speed += (speedAim - speed) * (1 - exp(-dt / 1.2))
        // The bass carries the lights along the edge: a push on each beat, a glide in between.
        if live { u.edgePos += t * direction * speed * (0.35 + 1.1 * pulse + 0.7 * bass) / Float(max(seconds, 0.3)) }
        if abs(u.edgePos) > 64 { u.edgePos -= 64 * (u.edgePos > 0 ? 1 : -1) }
        short += (e - short) * (1 - exp(-dt / 1.5)); long += (e - long) * (1 - exp(-dt / 10))
        withUnsafeMutableBytes(of: &u.kicks) { let k = $0.bindMemory(to: SIMD4<Float>.self); for i in 0..<6 { k[i].y = min(k[i].y + dt, 9) } }

        if live, beat != lastBeat { lastBeat = beat; onBeat(punch, beat) }
        if let only, fade == 0, u.edgeA != Float(only.rawValue) { u.edgeB = Float(only.rawValue); fade = 0.0001 }
        if fade > 0 {
            fade = min(1, fade + dt / 1.8); u.edgeMix = fade * fade * (3 - 2 * fade)
            if fade >= 1 { u.edgeA = u.edgeB; u.edgeMix = 0; fade = 0 }
        }
        out.flow = u.flow; out.hue = u.hue; out.mood = u.mood; out.kicks = u.kicks
        out.edgeA = u.edgeA; out.edgeB = u.edgeB; out.edgeMix = u.edgeMix; out.edgePos = u.edgePos
    }

    private mutating func onBeat(_ punch: Float, _ beat: Int) {
        beats += 1
        angle += stride * .random(in: 0.8...1.25)
        let hit = (0.55 + 0.45 * min(1, punch)) * (beat % 4 == 0 ? 1 : .random(in: 0.65...0.88))
        let k = SIMD4<Float>(angle.truncatingRemainder(dividingBy: 6.2831853), 0, hit * strength, .random(in: 0...1))
        withUnsafeMutableBytes(of: &u.kicks) { $0.bindMemory(to: SIMD4<Float>.self)[kick] = k }
        kick = (kick + 1) % 6
        // Change moves on a bar line, sooner when the song lifts or drops.
        guard beat % 4 == 0, fade == 0, beats >= (tour ? 8 : abs(short - long) > 0.16 ? 8 : length) else { return }
        beats = 0; length = [12, 16, 16, 24].randomElement()!
        let next = only ?? Move.allCases.filter { $0.rawValue != Int(u.edgeA) }.randomElement()!
        if only == nil { u.edgeB = Float(next.rawValue); fade = 0.0001 }
        aim = Bool.random() ? 1 : -1; speedAim = .random(in: 0.075...0.14); stride = .random(in: 0.8...2.0) * aim
        log.append("\(next)")
    }
}
