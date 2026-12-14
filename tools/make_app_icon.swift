import AppKit
import CoreGraphics
let N: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(N), height: Int(N), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r, g, b, a])! }
// Deep water background (same tones as the app's header).
let bg = CGGradient(colorsSpace: cs, colors: [c(0.07, 0.20, 0.28), c(0.05, 0.08, 0.12)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: N), end: CGPoint(x: N, y: 0), options: [])
// Soft glow upper left.
let glow = CGGradient(colorsSpace: cs, colors: [c(0.45, 0.74, 0.93, 0.28), c(0.45, 0.74, 0.93, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 330, y: 760), startRadius: 0, endCenter: CGPoint(x: 330, y: 760), endRadius: 520, options: [])
// Faint contour lines.
ctx.setStrokeColor(c(0.45, 0.74, 0.93, 0.10)); ctx.setLineWidth(3)
for i in 0..<11 {
    let y0 = CGFloat(i) * 105 - 60
    ctx.move(to: CGPoint(x: 0, y: y0))
    var x: CGFloat = 0
    while x <= N { ctx.addLine(to: CGPoint(x: x, y: y0 + 22 * sin(x / 150 + CGFloat(i) * 0.7) + 12 * sin(x / 61 + CGFloat(i)))); x += 8 }
    ctx.strokePath()
}
// Lake (upper left) feeding a winding river to the lower right.
let lake = CGMutablePath()
lake.move(to: CGPoint(x: 170, y: 800))
lake.addCurve(to: CGPoint(x: 420, y: 870), control1: CGPoint(x: 230, y: 900), control2: CGPoint(x: 350, y: 905))
lake.addCurve(to: CGPoint(x: 560, y: 700), control1: CGPoint(x: 520, y: 830), control2: CGPoint(x: 600, y: 760))
lake.addCurve(to: CGPoint(x: 380, y: 690), control1: CGPoint(x: 520, y: 650), control2: CGPoint(x: 440, y: 720))
lake.addCurve(to: CGPoint(x: 170, y: 800), control1: CGPoint(x: 300, y: 650), control2: CGPoint(x: 150, y: 700))
lake.closeSubpath()
ctx.addPath(lake); ctx.setFillColor(c(0.20, 0.45, 0.66)); ctx.fillPath()
ctx.addPath(lake); ctx.setStrokeColor(c(0.45, 0.74, 0.93)); ctx.setLineWidth(10); ctx.strokePath()
let river = CGMutablePath()
river.move(to: CGPoint(x: 560, y: 700))
river.addCurve(to: CGPoint(x: 640, y: 520), control1: CGPoint(x: 700, y: 660), control2: CGPoint(x: 520, y: 580))
river.addCurve(to: CGPoint(x: 760, y: 360), control1: CGPoint(x: 780, y: 470), control2: CGPoint(x: 620, y: 400))
river.addCurve(to: CGPoint(x: 880, y: 150), control1: CGPoint(x: 920, y: 320), control2: CGPoint(x: 760, y: 200))
ctx.setLineCap(.round); ctx.setLineJoin(.round)
ctx.addPath(river); ctx.setStrokeColor(c(0.45, 0.74, 0.93, 0.35)); ctx.setLineWidth(58); ctx.strokePath()
ctx.addPath(river); ctx.setStrokeColor(c(0.45, 0.74, 0.93)); ctx.setLineWidth(26); ctx.strokePath()
// Dam marker: generation orange.
ctx.setFillColor(c(0.96, 0.55, 0.20, 0.35)); ctx.fillEllipse(in: CGRect(x: 560 - 62, y: 700 - 62, width: 124, height: 124))
ctx.setFillColor(c(0.96, 0.55, 0.20)); ctx.fillEllipse(in: CGRect(x: 560 - 40, y: 700 - 40, width: 80, height: 80))
let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
