// Renders MyNotch's original app icon (1024×1024 PNG). Usage: swift Tools/make_icon.swift out.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
), let gctx = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("context") }
NSGraphicsContext.current = gctx
let ctx = gctx.cgContext
let rgb = CGColorSpaceCreateDeviceRGB()

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

// macOS icon grid: 824×824 body centred in 1024 canvas.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)

// Drop shadow.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: color(0x000000, 0.45))
ctx.addPath(bodyPath)
ctx.setFillColor(color(0x0B0A14))
ctx.fillPath()
ctx.restoreGState()

// Background gradient + glow.
ctx.saveGState()
ctx.addPath(bodyPath)
ctx.clip()
let bg = CGGradient(colorsSpace: rgb, colors: [color(0x2A1F6E), color(0x120F2E), color(0x07070C)] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
let glow = CGGradient(colorsSpace: rgb, colors: [color(0x7C5CFF, 0.55), color(0x7C5CFF, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 760), startRadius: 0, endCenter: CGPoint(x: 512, y: 760), endRadius: 420, options: [])
let glow2 = CGGradient(colorsSpace: rgb, colors: [color(0x22D3EE, 0.22), color(0x22D3EE, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow2, startCenter: CGPoint(x: 300, y: 260), startRadius: 0, endCenter: CGPoint(x: 300, y: 260), endRadius: 380, options: [])

// The island: hangs from the top edge with concave shoulders.
let top: CGFloat = 924
let islandWidth: CGFloat = 560
let islandHeight: CGFloat = 230
let s: CGFloat = 34      // shoulder
let c: CGFloat = 92      // bottom corner
let minX = 512 - islandWidth / 2, maxX = 512 + islandWidth / 2, bottom = top - islandHeight
let k: CGFloat = 0.62
let island = CGMutablePath()
island.move(to: CGPoint(x: minX, y: top))
island.addCurve(to: CGPoint(x: minX + s, y: top - s), control1: CGPoint(x: minX + s * k, y: top), control2: CGPoint(x: minX + s, y: top - s * (1 - k)))
island.addLine(to: CGPoint(x: minX + s, y: bottom + c))
island.addCurve(to: CGPoint(x: minX + s + c, y: bottom), control1: CGPoint(x: minX + s, y: bottom + c * (1 - k)), control2: CGPoint(x: minX + s + c * (1 - k), y: bottom))
island.addLine(to: CGPoint(x: maxX - s - c, y: bottom))
island.addCurve(to: CGPoint(x: maxX - s, y: bottom + c), control1: CGPoint(x: maxX - s - c * (1 - k), y: bottom), control2: CGPoint(x: maxX - s, y: bottom + c * (1 - k)))
island.addLine(to: CGPoint(x: maxX - s, y: top - s))
island.addCurve(to: CGPoint(x: maxX, y: top), control1: CGPoint(x: maxX - s, y: top - s * (1 - k)), control2: CGPoint(x: maxX - s * k, y: top))
island.closeSubpath()

// Neon rim under the island.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 40, color: color(0x8B5CF6, 0.9))
ctx.addPath(island)
ctx.setStrokeColor(color(0xA78BFA, 0.9))
ctx.setLineWidth(10)
ctx.strokePath()
ctx.restoreGState()

ctx.addPath(island)
ctx.setFillColor(color(0x000000))
ctx.fillPath()

// Album art tile (left).
let art = CGRect(x: minX + s + 52, y: bottom + 52, width: 112, height: 112)
ctx.saveGState()
ctx.addPath(CGPath(roundedRect: art, cornerWidth: 28, cornerHeight: 28, transform: nil))
ctx.clip()
let artGradient = CGGradient(colorsSpace: rgb, colors: [color(0xFF7A59), color(0xFF3D8B), color(0x8B5CF6)] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(artGradient, start: CGPoint(x: art.minX, y: art.maxY), end: CGPoint(x: art.maxX, y: art.minY), options: [])
ctx.restoreGState()

// Level-meter bars (right).
let heights: [CGFloat] = [70, 118, 88, 132, 60]
let barWidth: CGFloat = 20, gap: CGFloat = 14
var x = maxX - s - 52 - CGFloat(heights.count) * barWidth - CGFloat(heights.count - 1) * gap
let midY = bottom + 108
let barGradient = CGGradient(colorsSpace: rgb, colors: [color(0x34F5C5), color(0x22D3EE)] as CFArray, locations: [0, 1])!
for h in heights {
    let bar = CGRect(x: x, y: midY - h / 2, width: barWidth, height: h)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: bar, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil))
    ctx.clip()
    ctx.drawLinearGradient(barGradient, start: CGPoint(x: x, y: bar.minY), end: CGPoint(x: x, y: bar.maxY), options: [])
    ctx.restoreGState()
    x += barWidth + gap
}

// Subtle glass highlight.
let shine = CGGradient(colorsSpace: rgb, colors: [color(0xFFFFFF, 0.10), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(shine, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 420), options: [])
ctx.restoreGState()

// Thin inner border.
ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 2, dy: 2), cornerWidth: 184, cornerHeight: 184, transform: nil))
ctx.setStrokeColor(color(0xFFFFFF, 0.08))
ctx.setLineWidth(4)
ctx.strokePath()

NSGraphicsContext.current = nil
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("png") }
try png.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
