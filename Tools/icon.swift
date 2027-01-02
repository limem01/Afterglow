// Draws the app icon: a dark album cover with its colours glowing softly behind it. Usage: icon out.png
import AppKit
import CoreImage
let n = 1024, space = CGColorSpace(name: CGColorSpace.sRGB)!, whole = CGRect(x: 0, y: 0, width: n, height: n)
func canvas() -> CGContext { CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)! }
func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
func rounded(_ side: Double, _ radius: Double) -> CGPath { CGPath(roundedRect: CGRect(x: 512 - side / 2, y: 512 - side / 2, width: side, height: side), cornerWidth: radius, cornerHeight: radius, transform: nil) }
// One sweep of colour, warm at the top right and cool at the bottom left.
let sweep = CGGradient(colorsSpace: space, colors: [rgb(0.20, 0.45, 1), rgb(0.55, 0.32, 1), rgb(1, 0.30, 0.58), rgb(1, 0.62, 0.32)] as CFArray, locations: [0, 0.36, 0.68, 1])!
let ci = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!])
func glow(_ side: Double, _ blur: Double) -> CGImage {
    let c = canvas(); c.addPath(rounded(side, side * 0.2)); c.clip()
    c.drawLinearGradient(sweep, start: CGPoint(x: 512 - side / 2, y: 512 - side / 2), end: CGPoint(x: 512 + side / 2, y: 512 + side / 2), options: [])
    let i = CIImage(cgImage: c.makeImage()!).applyingGaussianBlur(sigma: blur).cropped(to: whole)
    return ci.createCGImage(i, from: whole, format: .RGBA8, colorSpace: space)!
}
let c = canvas()
if !CommandLine.arguments.contains("--full") { c.addPath(rounded(824, 186)); c.clip() }
c.setFillColor(rgb(0.025, 0.025, 0.035)); c.fill(whole)
c.setBlendMode(.screen)
let wide = glow(500, 80), near = glow(446, 20)
c.setAlpha(1); c.draw(wide, in: whole); c.setAlpha(0.6); c.draw(wide, in: whole)      // the wide, soft light
c.setAlpha(1); c.draw(near, in: whole); c.draw(near, in: whole)         // the bright light close to the cover
c.setBlendMode(.normal)
c.addPath(rounded(410, 82)); c.setFillColor(rgb(0.025, 0.025, 0.035)); c.fillPath()
let out = NSBitmapImageRep(cgImage: c.makeImage()!)
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
