import SwiftUI
#if os(macOS)
typealias PlatformColor = NSColor
#else
typealias PlatformColor = UIColor
#endif

struct Track: Equatable { var title = "", artist = "", duration = 0.0 }

enum Palette {
    static let fallback: [SIMD4<Float>] = [[1, 0.25, 0.75, 1], [0.75, 0.2, 1, 1], [0.4, 0.3, 1, 1], [0.75, 0.2, 1, 1]]

    /// Four colours taken from the cover itself, ordered by hue so neighbours blend smoothly.
    static func pick(_ image: CGImage) -> [SIMD4<Float>]? {
        let n = 64, bins = 24
        // The context owns its memory: lending it a Swift array is only safe during the call itself.
        guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let px = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        c.interpolationQuality = .medium
        c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        defer { withExtendedLifetime(c) {} }
        var weight = [Float](repeating: 0, count: bins), sum = [SIMD4<Float>](repeating: .zero, count: bins)
        var grey = SIMD4<Float>.zero, greyWeight: Float = 0
        for i in 0..<n * n {
            let v = SIMD4<Float>(Float(px[i*4]), Float(px[i*4+1]), Float(px[i*4+2]), 255) / 255
            let hi = max(v.x, v.y, v.z), lo = min(v.x, v.y, v.z), chroma = hi - lo
            grey += v * hi; greyWeight += hi
            guard chroma > 0.08 else { continue }
            let h = hi == v.x ? (v.y - v.z) / chroma : hi == v.y ? 2 + (v.z - v.x) / chroma : 4 + (v.x - v.y) / chroma
            let bin = Int((h < 0 ? h + 6 : h) / 6 * Float(bins)) % bins, w = chroma * chroma.squareRoot()
            weight[bin] += w; sum[bin] += v * w
        }
        // A light cannot show a dark colour, so keep hue and saturation and raise only the brightness.
        func light(_ v: SIMD4<Float>) -> SIMD4<Float> { var o = v / max(v.x, v.y, v.z, 0.01); o.w = 1; return o }
        guard weight.reduce(0, +) > Float(n * n) * 0.006 else {
            let g = light(greyWeight > 0 ? grey / greyWeight : [1, 1, 1, 1]), d = SIMD4<Float>(g.x * 0.5, g.y * 0.53, g.z * 0.6, 1)
            return [g, d, g, d]
        }
        var chosen: [Int] = []
        for b in weight.indices.sorted(by: { weight[$0] > weight[$1] }) where chosen.count < 4 {
            if let f = chosen.first, weight[b] < weight[f] * 0.06 { break }
            if chosen.allSatisfy({ let d = abs($0 - b); return min(d, bins - d) >= 2 }) { chosen.append(b) }
        }
        let c4 = chosen.sorted().map { light(sum[$0] / weight[$0]) }
        switch c4.count {
        case 1: let d = c4[0], deep = SIMD4<Float>(d.x * 0.55, d.y * 0.55, d.z * 0.55, 1); return [d, deep, d, deep]
        case 2: return [c4[0], c4[1], c4[0], c4[1]]
        case 3: return [c4[0], c4[1], c4[2], c4[1]]
        default: return c4
        }
    }

    static func demoArt() -> CGImage {
        let n = 800, c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: n, height: n))
        c.translateBy(x: 400, y: 400); c.setLineCap(.round)
        for ring in 0..<3 {
            for i in 0..<12 {
                c.saveGState(); c.rotate(by: CGFloat(i) * .pi / 6 + CGFloat(ring) * 0.2)
                let hue = [0.88, 0.76, 0.52][ring] + CGFloat(i % 3) * 0.03
                c.setStrokeColor(PlatformColor(hue: hue, saturation: 0.85, brightness: 1, alpha: 1).cgColor)
                c.setLineWidth(CGFloat(26 - ring * 6))
                let r = CGFloat(110 + ring * 85)
                c.move(to: CGPoint(x: r, y: 0)); c.addQuadCurve(to: CGPoint(x: r + 60, y: 60), control: CGPoint(x: r + 70, y: -10)); c.strokePath()
                c.restoreGState()
            }
        }
        return c.makeImage()!
    }
}
