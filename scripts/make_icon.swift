// Renders the app icon: swift scripts/make_icon.swift <output.png>
import AppKit

let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let cs = CGColorSpaceCreateDeviceRGB()
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a) }
func gradient(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)! }

// Squircle body on the standard macOS icon grid.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: rgb(0, 0, 30, 0.45))
ctx.addPath(bodyPath); ctx.setFillColor(rgb(20, 24, 70)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()
ctx.drawLinearGradient(gradient([rgb(84, 210, 255), rgb(46, 104, 255), rgb(64, 34, 170)], [0, 0.5, 1]),
                       start: CGPoint(x: 180, y: 924), end: CGPoint(x: 860, y: 100), options: [])
// Soft light bloom, top-left.
ctx.drawRadialGradient(gradient([rgb(255, 255, 255, 0.35), rgb(255, 255, 255, 0)], [0, 1]),
                       startCenter: CGPoint(x: 300, y: 860), startRadius: 0, endCenter: CGPoint(x: 300, y: 860), endRadius: 520, options: [])

// Frosted glass panel.
let panel = CGRect(x: 196, y: 236, width: 632, height: 552)
let panelPath = CGPath(roundedRect: panel, cornerWidth: 84, cornerHeight: 84, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 40, color: rgb(10, 10, 60, 0.35))
ctx.addPath(panelPath); ctx.setFillColor(rgb(255, 255, 255, 0.16)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(panelPath); ctx.clip()
ctx.drawLinearGradient(gradient([rgb(255, 255, 255, 0.28), rgb(255, 255, 255, 0.02)], [0, 1]),
                       start: CGPoint(x: 0, y: panel.maxY), end: CGPoint(x: 0, y: panel.midY), options: [])
ctx.restoreGState()
ctx.addPath(panelPath); ctx.setStrokeColor(rgb(255, 255, 255, 0.55)); ctx.setLineWidth(3); ctx.strokePath()

// Script lines: already read (dim), current (bright with accent word), upcoming (fading).
func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ color: CGColor, h: CGFloat = 44) {
    ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: h / 2, cornerHeight: h / 2, transform: nil))
    ctx.setFillColor(color); ctx.fillPath()
}
let left: CGFloat = 268
bar(left, 676, 300, rgb(255, 255, 255, 0.38)); bar(left + 324, 676, 160, rgb(255, 255, 255, 0.38))
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 28, color: rgb(140, 240, 255, 0.9))
bar(left, 576, 150, rgb(255, 255, 255)); bar(left + 174, 576, 140, rgb(150, 238, 255)); bar(left + 338, 576, 150, rgb(255, 255, 255))
ctx.restoreGState()
bar(left, 476, 400, rgb(255, 255, 255, 0.8)); bar(left + 424, 476, 64, rgb(255, 255, 255, 0.8))
bar(left, 376, 240, rgb(255, 255, 255, 0.5)); bar(left + 264, 376, 180, rgb(255, 255, 255, 0.5))
bar(left, 286, 330, rgb(255, 255, 255, 0.22), h: 40)

// Reading marker.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 18, color: rgb(140, 240, 255, 0.9))
let m = CGMutablePath(); m.move(to: CGPoint(x: 222, y: 568)); m.addLine(to: CGPoint(x: 248, y: 598)); m.addLine(to: CGPoint(x: 222, y: 628)); m.closeSubpath()
ctx.addPath(m); ctx.setFillColor(rgb(150, 238, 255)); ctx.fillPath()
ctx.restoreGState()

// Glass rim and top sheen on the body.
ctx.drawLinearGradient(gradient([rgb(255, 255, 255, 0.22), rgb(255, 255, 255, 0)], [0, 1]),
                       start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 700), options: [])
ctx.restoreGState()
ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 2, dy: 2), cornerWidth: 184, cornerHeight: 184, transform: nil))
ctx.setStrokeColor(rgb(255, 255, 255, 0.35)); ctx.setLineWidth(4); ctx.strokePath()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
