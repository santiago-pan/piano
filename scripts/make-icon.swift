// Draws the Grand Piano app icon: a close-up of ivory and ebony keys under a
// glossy black fallboard, one key lit in the app's amber.
// Usage: swift scripts/make-icon.swift <out.png>   (1024×1024)
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Work in top-left coordinates.
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

func linear(_ colors: [CGColor], _ locations: [CGFloat], from: CGPoint, to: CGPoint) {
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

// macOS icon grid: 824 pt body centred in 1024, continuous-corner radius ≈ 185.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: rgb(0, 0, 0, 0.45))
ctx.addPath(shape)
ctx.setFillColor(rgb(18, 15, 12))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(shape)
ctx.clip()

let keysTop: CGFloat = 470
let glow = CGGradient(colorsSpace: space, colors: [rgb(240, 172, 70, 0.30), rgb(240, 172, 70, 0)] as CFArray,
                      locations: [0, 1])!

// Glossy black fallboard above the keys
ctx.saveGState()
ctx.clip(to: CGRect(x: 0, y: 0, width: size, height: keysTop - 26))
linear([rgb(46, 39, 33), rgb(22, 19, 16), rgb(10, 9, 8)], [0, 0.55, 1],
       from: CGPoint(x: 0, y: 100), to: CGPoint(x: 0, y: keysTop))
// Soft reflection sweeping across the lacquer
ctx.setBlendMode(.screen)
linear([rgb(255, 236, 200, 0), rgb(255, 236, 200, 0.15), rgb(255, 236, 200, 0)], [0, 0.5, 1],
       from: CGPoint(x: 230, y: 120), to: CGPoint(x: 560, y: 420))
ctx.setBlendMode(.normal)
// Warm glow rising from the lit key
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 444, y: keysTop - 26), startRadius: 0,
                       endCenter: CGPoint(x: 444, y: keysTop - 26), endRadius: 250, options: [])
ctx.restoreGState()

// Brass rail and red felt along the back of the keys
ctx.setFillColor(rgb(214, 168, 92))
ctx.fill(CGRect(x: 0, y: keysTop - 26, width: size, height: 6))
ctx.setFillColor(rgb(10, 9, 8))
ctx.fill(CGRect(x: 0, y: keysTop - 20, width: size, height: 6))
ctx.setFillColor(rgb(110, 20, 24))
ctx.fill(CGRect(x: 0, y: keysTop - 14, width: size, height: 14))

// White keys: six across the body, running off the bottom edge.
let whiteCount = 6
let kw = body.width / CGFloat(whiteCount)
let lit = 2 // the E key
for i in 0..<whiteCount {
    let r = CGRect(x: body.minX + CGFloat(i) * kw + 3, y: keysTop, width: kw - 6, height: 500)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 10, cornerHeight: 10, transform: nil))
    ctx.clip()
    if i == lit {
        linear([rgb(250, 214, 150), rgb(236, 170, 72), rgb(214, 140, 44)], [0, 0.55, 1],
               from: CGPoint(x: 0, y: keysTop), to: CGPoint(x: 0, y: 924))
    } else {
        linear([rgb(252, 249, 242), rgb(238, 233, 222), rgb(220, 213, 199)], [0, 0.6, 1],
               from: CGPoint(x: 0, y: keysTop), to: CGPoint(x: 0, y: 924))
    }
    // shade under the felt
    linear([rgb(0, 0, 0, 0.22), rgb(0, 0, 0, 0)], [0, 1],
           from: CGPoint(x: 0, y: keysTop), to: CGPoint(x: 0, y: keysTop + 26))
    ctx.restoreGState()
}

// Black keys between C–D, D–E, F–G, G–A
for boundary in [1, 2, 4, 5] {
    let bw = kw * 0.58
    let x = body.minX + CGFloat(boundary) * kw - bw / 2
    let r = CGRect(x: x, y: keysTop - 4, width: bw, height: 250)
    let path = CGPath(roundedRect: r, cornerWidth: 12, cornerHeight: 12, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 18, color: rgb(0, 0, 0, 0.5))
    ctx.addPath(path)
    ctx.setFillColor(rgb(12, 11, 10))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    linear([rgb(58, 52, 47), rgb(22, 20, 18), rgb(8, 7, 7)], [0, 0.35, 1],
           from: CGPoint(x: 0, y: r.minY), to: CGPoint(x: 0, y: r.maxY))
    // front bevel highlight
    ctx.setFillColor(rgb(255, 255, 255, 0.10))
    ctx.fill(CGRect(x: r.minX + bw * 0.14, y: r.maxY - 44, width: bw * 0.72, height: 30))
    ctx.restoreGState()
}
ctx.restoreGState()

// Hairline edge so the icon reads on dark docks
ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 1, dy: 1), cornerWidth: 184, cornerHeight: 184, transform: nil))
ctx.setStrokeColor(rgb(255, 255, 255, 0.08))
ctx.setLineWidth(2)
ctx.strokePath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
