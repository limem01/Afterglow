// Draws the app icon: a dark tile with soft colour behind a small cover and light on its edge. Usage: swift Tools/icon.swift out.png
import AppKit
let n = 1024.0, c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
let tile = CGRect(x: 100, y: 100, width: 824, height: 824), shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
c.addPath(shape); c.clip()
c.setFillColor(rgb(0.02, 0.02, 0.04)); c.fill(tile)
func glow(_ x: Double, _ y: Double, _ r: Double, _ k: (Double, Double, Double), _ a: Double) {
    let stops = (0...12).map { Double($0) / 12 }, colors = stops.map { rgb(k.0, k.1, k.2, a * exp(-$0 * $0 * 4.5) * (1 - $0)) }
    c.drawRadialGradient(CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: stops.map { CGFloat($0) })!, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
}
let blue = (0.22, 0.50, 1.0), pink = (1.0, 0.28, 0.62), amber = (1.0, 0.58, 0.25), violet = (0.55, 0.30, 1.0)
c.setBlendMode(.screen)
glow(330, 640, 520, violet, 0.95); glow(720, 690, 480, pink, 0.95); glow(690, 340, 480, amber, 0.9); glow(330, 350, 460, blue, 0.95)
for (w, a) in [(70.0, 0.10), (44, 0.18), (24, 0.35), (10, 0.9)] {
    c.saveGState(); c.addPath(shape); c.setLineWidth(w); c.replacePathWithStrokedPath(); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [rgb(0.35, 0.62, 1, a), rgb(0.7, 0.4, 1, a * 0.5), rgb(1, 0.4, 0.7, a), rgb(1, 0.65, 0.35, a)] as CFArray, locations: [0, 0.35, 0.65, 1])!, start: CGPoint(x: 100, y: 300), end: CGPoint(x: 924, y: 760), options: [])
    c.restoreGState()
}
c.setBlendMode(.normal)
let card = CGRect(x: 352, y: 352, width: 320, height: 320)
c.setShadow(offset: CGSize(width: 0, height: -14), blur: 50, color: rgb(0, 0, 0, 0.8))
c.addPath(CGPath(roundedRect: card, cornerWidth: 44, cornerHeight: 44, transform: nil)); c.setFillColor(rgb(0.03, 0.03, 0.05)); c.fillPath()
c.setShadow(offset: .zero, blur: 0, color: nil)
for (i, h) in [70.0, 140, 190, 110, 60].enumerated() {
    let x = 410 + Double(i) * 45
    c.addPath(CGPath(roundedRect: CGRect(x: x, y: 512 - h / 2, width: 24, height: h), cornerWidth: 12, cornerHeight: 12, transform: nil)); c.setFillColor(rgb(1, 1, 1, 0.95)); c.fillPath()
}
let out = NSBitmapImageRep(cgImage: c.makeImage()!)
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
