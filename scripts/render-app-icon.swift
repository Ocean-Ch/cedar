// Renders Cedar's app icon with CoreGraphics — the source of truth for the
// PNGs in Cedar/Resources/Assets.xcassets/AppIcon.appiconset.
//
// The mark: a Lebanon cedar whose flat tiers are the app's "tapered branch"
// divider given body, lamplit from above (Lamplit Oak amber fading to cream)
// on the Forest Floor green, with the canvas grain the app itself uses.
//
//   swift scripts/render-app-icon.swift /tmp/icon-ios.png ios   # full-bleed square; iOS masks it
//   swift scripts/render-app-icon.swift /tmp/icon-mac.png mac   # inset rounded square + shadow
//
// Then regenerate the set: the iOS 1024 flattened (`magick … -alpha off`, the
// App Store rejects alpha) and the mac 16–512 @1x/@2x resized from the mac render.
import AppKit
import CoreGraphics

let args = CommandLine.arguments
let outPath = args[1]
let mode = args.count > 2 ? args[2] : "ios"
let S: CGFloat = 1024

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Flip so y grows downward, like a design canvas.
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)

// Artboard: the full square on iOS (the system masks it); an inset
// rounded square with a soft shadow on macOS, per Apple's grid.
let art: CGRect
if mode == "mac" {
    art = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: art, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.35))
    ctx.addPath(shape); ctx.setFillColor(rgb(0x173124)); ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(shape); ctx.clip()
} else {
    art = CGRect(x: 0, y: 0, width: S, height: S)
}
let u = art.width / 1024          // unit: 1/1024 of the artboard
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: art.minX + x * u, y: art.minY + y * u) }

// Ground: deep forest green, lit slightly from the upper left.
let ground = CGGradient(colorsSpace: cs, colors: [rgb(0x2d4739), rgb(0x173124), rgb(0x0f2219)] as CFArray,
                        locations: [0, 0.55, 1])!
ctx.drawLinearGradient(ground, start: P(160, 40), end: P(860, 1000), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
// A faint lamp glow behind the crown.
let glow = CGGradient(colorsSpace: cs, colors: [rgb(0xe0b27a, 0.16), rgb(0xe0b27a, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: P(512, 430), startRadius: 0, endCenter: P(512, 430), endRadius: 420 * u, options: [])

let cream = 0xede1ce as UInt32
let amber = 0xe0b27a as UInt32

/// One plate of foliage: a flat top that arches gently, a near-straight
/// underside, and tips that droop and fade to nothing — the app's "tapered
/// branch" given body.
func plate(cx: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, color: UInt32, alpha: CGFloat = 1) {
    let droop = h * 0.45
    let l = P(cx - w / 2, y + droop), r = P(cx + w / 2, y + droop)
    let path = CGMutablePath()
    path.move(to: l)
    path.addCurve(to: r, control1: P(cx - w * 0.30, y - h * 1.25), control2: P(cx + w * 0.30, y - h * 1.25))
    path.addCurve(to: l, control1: P(cx + w * 0.18, y + h * 0.75), control2: P(cx - w * 0.18, y + h * 0.75))
    path.closeSubpath()
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    let fade = CGGradient(colorsSpace: cs,
                          colors: [rgb(color, 0.0), rgb(color, 0.85 * alpha), rgb(color, alpha), rgb(color, 0.85 * alpha), rgb(color, 0.0)] as CFArray,
                          locations: [0, 0.18, 0.5, 0.82, 1])!
    ctx.drawLinearGradient(fade, start: l, end: r, options: [])
    ctx.restoreGState()
}

/// Lamp light from above: top tiers take the amber, lower ones settle to cream.
func lit(_ t: CGFloat) -> UInt32 {
    func ch(_ c: UInt32, _ sh: UInt32) -> CGFloat { CGFloat((c >> sh) & 0xff) }
    let mix = { (sh: UInt32) -> UInt32 in UInt32((ch(amber, sh) * (1 - t) + ch(cream, sh) * t).rounded()) }
    return (mix(16) << 16) | (mix(8) << 8) | mix(0)
}

/// A tier: a main plate with a shorter one riding on it, offset to one side,
/// so each layer of foliage reads as grown rather than turned on a lathe.
func tier(cx: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, side: CGFloat, light: CGFloat) {
    plate(cx: cx, y: y, w: w, h: h, color: lit(light))
    plate(cx: cx + side * w * 0.16, y: y - h * 1.1, w: w * 0.55, h: h * 0.72, color: lit(max(0, light - 0.25)), alpha: 0.96)
}

// Trunk: slender, rising from the ground line and ending inside the crown.
let trunk = CGMutablePath()
trunk.move(to: P(496, 842)); trunk.addLine(to: P(528, 842))
trunk.addCurve(to: P(514, 330), control1: P(521, 650), control2: P(518, 420))
trunk.addCurve(to: P(499, 842), control1: P(510, 420), control2: P(503, 650))
trunk.closeSubpath()
ctx.addPath(trunk); ctx.setFillColor(rgb(cream, 0.88)); ctx.fillPath()

// Crown to base: broad, flat, lopsided — a Lebanon cedar, not a fir.
tier(cx: 548, y: 330, w: 330, h: 27, side: -1, light: 0.0)
tier(cx: 476, y: 446, w: 430, h: 30, side: 1, light: 0.45)
tier(cx: 548, y: 566, w: 520, h: 32, side: -1, light: 0.8)
tier(cx: 494, y: 690, w: 640, h: 34, side: 1, light: 1.0)

// Ground line: the divider itself, fading at both ends.
ctx.saveGState()
let gl = CGRect(x: P(212, 842).x, y: P(212, 842).y - 2.5 * u, width: 600 * u, height: 5 * u)
ctx.addPath(CGPath(roundedRect: gl, cornerWidth: 2.5 * u, cornerHeight: 2.5 * u, transform: nil)); ctx.clip()
let gfade = CGGradient(colorsSpace: cs, colors: [rgb(cream, 0), rgb(cream, 0.7), rgb(cream, 0)] as CFArray, locations: [0, 0.5, 1])!
ctx.drawLinearGradient(gfade, start: CGPoint(x: gl.minX, y: gl.midY), end: CGPoint(x: gl.maxX, y: gl.midY), options: [])
ctx.restoreGState()

// Paper grain, very light — the canvas texture the app itself uses.
srand48(7)
for _ in 0..<26000 {
    let x = art.minX + CGFloat(drand48()) * art.width, y = art.minY + CGFloat(drand48()) * art.height
    let a = CGFloat(drand48()) * 0.05
    ctx.setFillColor(drand48() < 0.5 ? rgb(0xffffff, a) : rgb(0x000000, a * 1.4))
    ctx.fill(CGRect(x: x, y: y, width: 1.6 * u, height: 1.6 * u))
}

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
