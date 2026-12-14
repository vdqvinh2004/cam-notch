// Draws the CamNotch app icon: the island as half an orange (cam) slice, hanging flat side up from the screen's dark top
// edge with the camera in its centre, and one drop of juice falling. It shares the Cam Group look with CamLid and
// cam-face: the same peel, leaf, cream tile in Light and night tile with stars in Dark (copied from cam-face's
// icon/make-app-icon.swift). Writes AppIcon.icon, an Icon Composer icon; scripts/build-app.sh compiles it.
// Usage: swift icon/make-app-icon.swift icon
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
func cg(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor { color(hex, alpha).cgColor }
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

// MARK: - Tiles

let nightColors: [UInt32] = [0x2D3D80, 0x0B1029]   // Icon Composer gradients take exactly two colours
let creamColors: [UInt32] = [0xFFF8EC, 0xFDE9CC]

func stars(scale: CGFloat = 1) {
    // Below the bezel: the top of this tile is the screen's edge.
    for (x, y, r, a) in [(200.0, 420.0, 5.0, 0.55), (300, 250, 3.5, 0.4), (760, 380, 4.5, 0.5), (840, 520, 3, 0.35),
                         (680, 200, 3, 0.3), (160, 580, 3, 0.3), (860, 240, 3.5, 0.4)] {
        color(0xFFFFFF, CGFloat(a)).setFill()
        let r = r * scale
        NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()
    }
}

// MARK: - The orange

/// Peel: lit from the top left, with a few dimples and a highlight.
func peel(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, r: CGFloat) {
    let g = CGGradient(colorsSpace: sRGB, colors: [cg(0xFFC864), cg(0xFF9A1F), cg(0xF07A0A), cg(0xC9520A)] as CFArray,
                       locations: [0, 0.35, 0.75, 1])!
    ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx - r * 0.35, y: cy + r * 0.35), startRadius: 0,
                           endCenter: CGPoint(x: cx, y: cy), endRadius: r, options: [])
    var seed: UInt64 = 7   // fixed, so every run draws the same dimples
    func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
    for _ in 0..<160 {
        let a = rnd() * .pi * 2, d = sqrt(rnd()) * r * 0.95
        let x = cx + cos(a) * d, y = cy + sin(a) * d, s = 3 + rnd() * 3
        color(0x8A3A00, 0.10).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - s / 2, y: y - s / 2, width: s, height: s)).fill()
    }
    let highlight = CGPoint(x: cx - r * 0.42, y: cy + r * 0.42)
    let hl = CGGradient(colorsSpace: sRGB, colors: [cg(0xFFFFFF, 0.55), cg(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(hl, startCenter: highlight, startRadius: 0, endCenter: highlight, endRadius: r * 0.38, options: [])
}

func leaf(_ ctx: CGContext, at p: CGPoint, length: CGFloat, angle: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: p.x, y: p.y); ctx.rotate(by: angle)
    color(0x5B3A1A).setFill()
    NSBezierPath(roundedRect: NSRect(x: -length * 0.06, y: -length * 0.05, width: length * 0.12, height: length * 0.22),
                 xRadius: length * 0.05, yRadius: length * 0.05).fill()
    let blade = NSBezierPath()
    blade.move(to: NSPoint(x: 0, y: length * 0.12))
    blade.curve(to: NSPoint(x: length, y: length * 0.42), controlPoint1: NSPoint(x: length * 0.25, y: length * 0.62),
                controlPoint2: NSPoint(x: length * 0.7, y: length * 0.7))
    blade.curve(to: NSPoint(x: 0, y: length * 0.12), controlPoint1: NSPoint(x: length * 0.72, y: length * 0.12),
                controlPoint2: NSPoint(x: length * 0.3, y: -length * 0.06))
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: cg(0x000000, 0.25))
    color(0x2E8B3A).setFill(); blade.fill()
    ctx.restoreGState()
    ctx.saveGState(); blade.addClip()
    NSGradient(colors: [color(0x7BD35A), color(0x2E8B3A)])!.draw(in: blade, angle: -60)
    ctx.restoreGState()
    let rib = NSBezierPath(); rib.move(to: NSPoint(x: length * 0.04, y: length * 0.14))
    rib.curve(to: NSPoint(x: length * 0.92, y: length * 0.41), controlPoint1: NSPoint(x: length * 0.4, y: length * 0.38),
              controlPoint2: NSPoint(x: length * 0.7, y: length * 0.42))
    color(0xD8F5C0, 0.7).setStroke(); rib.lineWidth = length * 0.025; rib.stroke()
    ctx.restoreGState()
}

/// The screen's top edge: a dark bezel across the tile, the camera housing's home.
let bezelBottom: CGFloat = 808

/// The island as half an orange slice, hanging flat side up from the bezel where the notch would be: rind, pith and
/// segments, with the camera lens in the slice's pithy centre and the leaf growing from the bezel beside it.
func slice(_ ctx: CGContext) {
    let cx: CGFloat = 512, cy = bezelBottom, r: CGFloat = 330
    let half = NSBezierPath()
    half.move(to: NSPoint(x: cx - r, y: cy))
    half.appendArc(withCenter: NSPoint(x: cx, y: cy), radius: r, startAngle: 180, endAngle: 360)
    half.close()
    // A soft shadow on the screen below.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: cg(0x5A2A00, 0.35))
    color(0xF07A0A).setFill(); half.fill()
    ctx.restoreGState()
    // Rind: the shared peel, lit from the top left.
    ctx.saveGState(); half.addClip(); peel(ctx, cx: cx, cy: cy, r: r); ctx.restoreGState()
    // Pith.
    let pithR = r - 26
    let pith = NSBezierPath()
    pith.move(to: NSPoint(x: cx - pithR, y: cy))
    pith.appendArc(withCenter: NSPoint(x: cx, y: cy), radius: pithR, startAngle: 180, endAngle: 360)
    pith.close()
    color(0xFFF3DC).setFill(); pith.fill()
    // Segments: five wedges with pith between them, juicier towards the rind.
    let count = 5, gap: CGFloat = 9, inner: CGFloat = 54, outer = pithR - 12
    let flesh = CGGradient(colorsSpace: sRGB, colors: [cg(0xFFC24A), cg(0xFF9A1F), cg(0xF5800E)] as CFArray,
                           locations: [0, 0.55, 1])!
    for i in 0..<count {
        let a0 = CGFloat.pi + CGFloat(i) * .pi / CGFloat(count), a1 = a0 + .pi / CGFloat(count)
        // Inset each side by half the gap, measured across the wedge, so the pith lines keep one width.
        let d0 = asin(gap / 2 / outer), d1 = asin(gap / 2 / inner)
        let wedge = NSBezierPath()
        wedge.move(to: NSPoint(x: cx + cos(a0 + d1) * inner, y: cy + sin(a0 + d1) * inner))
        wedge.line(to: NSPoint(x: cx + cos(a0 + d0) * outer, y: cy + sin(a0 + d0) * outer))
        wedge.appendArc(withCenter: NSPoint(x: cx, y: cy), radius: outer, startAngle: (a0 + d0) * 180 / .pi,
                        endAngle: (a1 - d0) * 180 / .pi)
        wedge.line(to: NSPoint(x: cx + cos(a1 - d1) * inner, y: cy + sin(a1 - d1) * inner))
        wedge.close()
        ctx.saveGState(); wedge.addClip()
        ctx.drawRadialGradient(flesh, startCenter: CGPoint(x: cx, y: cy), startRadius: inner,
                               endCenter: CGPoint(x: cx, y: cy), endRadius: outer, options: [])
        // Juice vesicles: a few light strokes along the wedge's middle.
        let mid = (a0 + a1) / 2
        color(0xFFFFFF, 0.22).setStroke()
        for (k, off) in [(-0.12), 0.12].enumerated() {
            let a = mid + CGFloat(off) * .pi / CGFloat(count)
            let v = NSBezierPath()
            let from = inner + 40 + CGFloat(k % 2) * 18, to = outer - 30 - CGFloat(k) * 10
            v.move(to: NSPoint(x: cx + cos(a) * from, y: cy + sin(a) * from))
            v.line(to: NSPoint(x: cx + cos(a) * to, y: cy + sin(a) * to))
            v.lineWidth = 7; v.lineCapStyle = .round; v.stroke()
        }
        ctx.restoreGState()
    }
    // The camera: a lens in the slice's centre, half under the bezel like the real one.
    let lensR: CGFloat = 24, lensC = NSPoint(x: cx, y: cy - 2)
    color(0x15110E).setFill()
    NSBezierPath(ovalIn: NSRect(x: lensC.x - lensR - 8, y: lensC.y - lensR - 8, width: (lensR + 8) * 2, height: (lensR + 8) * 2)).fill()
    color(0x2B3550).setFill()
    NSBezierPath(ovalIn: NSRect(x: lensC.x - lensR, y: lensC.y - lensR, width: lensR * 2, height: lensR * 2)).fill()
    color(0x7C8DB8, 0.85).setFill()
    NSBezierPath(ovalIn: NSRect(x: lensC.x - 12, y: lensC.y + 2, width: 9, height: 9)).fill()
}

func bezel(_ ctx: CGContext) {
    color(0x15110E).setFill()
    NSRect(x: 0, y: bezelBottom, width: 1024, height: 1024 - bezelBottom).fill()
}

/// Bezel, slice and leaf on a transparent canvas, drawn for an 824 pt tile centred in 1024.
func orange(_ ctx: CGContext) {
    bezel(ctx)
    slice(ctx)
    leaf(ctx, at: CGPoint(x: 512 + 58, y: bezelBottom + 4), length: 120, angle: 0.12)
    drop(ctx, at: CGPoint(x: 512, y: 330), size: 64)
}

/// One drop of juice falling from the slice: the island is live.
func drop(_ ctx: CGContext, at p: CGPoint, size: CGFloat) {
    let d = NSBezierPath()
    d.move(to: NSPoint(x: p.x, y: p.y + size * 1.5))
    d.curve(to: NSPoint(x: p.x + size / 2, y: p.y), controlPoint1: NSPoint(x: p.x + size * 0.1, y: p.y + size * 1.05),
            controlPoint2: NSPoint(x: p.x + size / 2, y: p.y + size * 0.55))
    d.appendArc(withCenter: NSPoint(x: p.x, y: p.y), radius: size / 2, startAngle: 0, endAngle: 180, clockwise: true)
    d.curve(to: NSPoint(x: p.x, y: p.y + size * 1.5), controlPoint1: NSPoint(x: p.x - size / 2, y: p.y + size * 0.55),
            controlPoint2: NSPoint(x: p.x - size * 0.1, y: p.y + size * 1.05))
    d.close()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: cg(0x5A2A00, 0.3))
    color(0xFF9A1F).setFill(); d.fill()
    ctx.restoreGState()
    ctx.saveGState(); d.addClip()
    NSGradient(colors: [color(0xFFC864), color(0xF07A0A)])!.draw(in: d, angle: -60)
    ctx.restoreGState()
    color(0xFFFFFF, 0.6).setFill()
    NSBezierPath(ovalIn: NSRect(x: p.x - size * 0.26, y: p.y - size * 0.02, width: size * 0.16, height: size * 0.26)).fill()
}

/// Icon Composer's canvas is the whole 1024 square: the artwork, drawn for an 824 pt tile, is scaled to fill it.
func fillComposerCanvas(_ ctx: CGContext) {
    let s: CGFloat = 1024 / 824
    ctx.translateBy(x: 512, y: 512); ctx.scaleBy(x: s, y: s); ctx.translateBy(x: -512, y: -512)
}

// MARK: - Output

func image(_ pixels: Int, _ draw: @escaping (CGContext) -> Void) -> NSImage {
    let size = CGFloat(pixels)
    return NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: size / 1024, y: size / 1024)
        draw(ctx); return true
    }
}

func png(_ image: NSImage, pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments[1])

// The Icon Composer icon, for macOS 26 and later: the tile is the icon's fill, which changes with the appearance.
// Each specialization list starts with the default value: a lone "dark" entry beside a plain key is ignored (ictool, 2026-12-04).
let composer = root.appendingPathComponent("AppIcon.icon")
let assets = composer.appendingPathComponent("Assets")
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
try png(image(1024) { fillComposerCanvas($0); orange($0) }, pixels: 1024).write(to: assets.appendingPathComponent("orange.png"))
try png(image(1024) { fillComposerCanvas($0); stars(scale: 0.8) }, pixels: 1024).write(to: assets.appendingPathComponent("stars.png"))
func composerColor(_ hex: UInt32) -> String {
    String(format: "extended-srgb:%.5f,%.5f,%.5f,1.00000", Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255,
           Double(hex & 0xFF) / 255)
}
func gradient(_ colors: [UInt32]) -> String {   // Icon Composer takes exactly two colours, top to bottom
    "{ \"linear-gradient\" : [ \"\(composerColor(colors.first!))\", \"\(composerColor(colors.last!))\" ] }"
}
let json = """
{
  "fill-specializations" : [
    { "value" : \(gradient(creamColors)) },
    { "appearance" : "dark", "value" : \(gradient(nightColors)) }
  ],
  "groups" : [
    {
      "layers" : [
        {
          "name" : "Orange",
          "image-name" : "orange.png",
          "glass" : false
        },
        {
          "name" : "Stars",
          "image-name" : "stars.png",
          "hidden-specializations" : [ { "value" : true }, { "appearance" : "dark", "value" : false } ],
          "glass" : false
        }
      ]
    }
  ],
  "supported-platforms" : {
    "squares" : [ "macOS" ]
  }
}

"""
try json.write(to: composer.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)

