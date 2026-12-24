import AppKit
import CoreGraphics
import Foundation

// Renders a crisp vector macOS app icon for MacLoad (1024x1024 base)
// and generates Resources/AppIcon.icns + Resources/AppIcon-preview.png.

func makeIconBitmap(size: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    let s = CGFloat(size)
    cg.clear(CGRect(x: 0, y: 0, width: s, height: s))

    // macOS standard icon safe grid (824x824 centered in 1024x1024)
    let inset = s * (100.0 / 1024.0)
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.225

    // Subtle drop shadow
    cg.saveGState()
    if size >= 64 {
        cg.setShadow(
            offset: CGSize(width: 0, height: -s * 0.018),
            blur: s * 0.036,
            color: NSColor(white: 0, alpha: 0.42).cgColor
        )
    }
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    cg.addPath(cardPath)
    cg.setFillColor(NSColor(srgbRed: 0.085, green: 0.095, blue: 0.115, alpha: 1.0).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle for gradient, inner sheen, and gauge
    cg.saveGState()
    cg.addPath(cardPath)
    cg.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(srgbRed: 0.145, green: 0.158, blue: 0.188, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.075, green: 0.082, blue: 0.102, alpha: 1.0).cgColor
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0])!
    cg.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: s / 2, y: cardRect.maxY),
        end: CGPoint(x: s / 2, y: cardRect.minY),
        options: []
    )

    // Subtle radial ambient glow behind gauge
    let center = CGPoint(x: s / 2, y: s * 0.485)
    let glowColors = [
        NSColor(srgbRed: 1.0, green: 0.78, blue: 0.25, alpha: 0.11).cgColor,
        NSColor(srgbRed: 1.0, green: 0.78, blue: 0.25, alpha: 0.0).cgColor
    ] as CFArray
    let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0])!
    cg.drawRadialGradient(
        glowGrad,
        startCenter: center,
        startRadius: 0,
        endCenter: center,
        endRadius: cardRect.width * 0.48,
        options: []
    )

    // Delicate inner border highlight
    cg.addPath(cardPath)
    cg.setStrokeColor(NSColor(white: 1.0, alpha: 0.12).cgColor)
    cg.setLineWidth(max(1.0, s * 0.008))
    cg.strokePath()

    // Gauge geometry (echoes the MacLoad menu bar speedometer)
    let radius = cardRect.width * 0.305
    let strokeWidth = cardRect.width * 0.068
    let startDeg: CGFloat = 228.0
    let endDeg: CGFloat = -48.0
    let totalSweep: CGFloat = 276.0

    func deg(_ d: CGFloat) -> CGFloat { d * .pi / 180.0 }

    // 1. Background track arc
    cg.saveGState()
    cg.setLineWidth(strokeWidth)
    cg.setLineCap(.round)
    cg.setStrokeColor(NSColor(white: 1.0, alpha: 0.13).cgColor)
    cg.addArc(center: center, radius: radius, startAngle: deg(startDeg), endAngle: deg(endDeg), clockwise: true)
    cg.strokePath()
    cg.restoreGState()

    // 2. Silky smooth segmented arc showing normal (white) -> elevated (amber) -> redline (red)
    let segments = 360
    let whiteColor = (r: CGFloat(0.95), g: CGFloat(0.96), b: CGFloat(0.98))
    let yellowColor = (r: CGFloat(1.00), g: CGFloat(0.83), b: CGFloat(0.08))
    let redColor = (r: CGFloat(1.00), g: CGFloat(0.28), b: CGFloat(0.23))

    func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    func lerpColor(_ a: (r: CGFloat, g: CGFloat, b: CGFloat), _ b: (r: CGFloat, g: CGFloat, b: CGFloat), t: CGFloat) -> CGColor {
        let k = min(max(t, 0), 1)
        return NSColor(
            srgbRed: a.r + (b.r - a.r) * k,
            green: a.g + (b.g - a.g) * k,
            blue: a.b + (b.b - a.b) * k,
            alpha: 1.0
        ).cgColor
    }

    for i in 0..<segments {
        let t0 = CGFloat(i) / CGFloat(segments)
        let t1 = CGFloat(i + 1) / CGFloat(segments)
        let a0 = startDeg - t0 * totalSweep
        let a1 = startDeg - t1 * totalSweep

        let col: CGColor
        if t0 < 0.72 {
            col = lerpColor(whiteColor, yellowColor, t: smoothstep(0.46, 0.72, t0))
        } else {
            col = lerpColor(yellowColor, redColor, t: smoothstep(0.72, 0.94, t0))
        }

        cg.saveGState()
        cg.setLineWidth(strokeWidth)
        cg.setLineCap(i == 0 || i == segments - 1 ? .round : .butt)
        cg.setStrokeColor(col)
        cg.addArc(center: center, radius: radius, startAngle: deg(a0 + 0.45), endAngle: deg(a1 - 0.45), clockwise: true)
        cg.strokePath()
        cg.restoreGState()
    }

    // 3. Subtle tick marks inside the arc for precision instrument feel
    if size >= 64 {
        let tickInner = radius - strokeWidth * 0.88
        let tickOuter = radius - strokeWidth * 0.66
        let tickCount = 5
        for i in 0..<tickCount {
            let t = CGFloat(i) / CGFloat(tickCount - 1)
            let ang = deg(startDeg - t * totalSweep)
            let p1 = CGPoint(x: center.x + cos(ang) * tickInner, y: center.y + sin(ang) * tickInner)
            let p2 = CGPoint(x: center.x + cos(ang) * tickOuter, y: center.y + sin(ang) * tickOuter)
            cg.saveGState()
            cg.setLineWidth(max(1.0, cardRect.width * 0.015))
            cg.setLineCap(.round)
            cg.setStrokeColor(NSColor(white: 1.0, alpha: 0.28).cgColor)
            cg.move(to: p1)
            cg.addLine(to: p2)
            cg.strokePath()
            cg.restoreGState()
        }
    }

    // 4. Precision needle pointing into the lively ~64% zone (just touching amber)
    let needleProgress: CGFloat = 0.64
    let needleAngle = deg(startDeg - needleProgress * totalSweep)
    let needleLen = radius * 0.72
    let needleTail = radius * 0.14
    let tip = CGPoint(x: center.x + cos(needleAngle) * needleLen, y: center.y + sin(needleAngle) * needleLen)
    let tail = CGPoint(x: center.x - cos(needleAngle) * needleTail, y: center.y - sin(needleAngle) * needleTail)

    cg.saveGState()
    if size >= 64 {
        cg.setShadow(
            offset: CGSize(width: 0, height: -s * 0.008),
            blur: s * 0.02,
            color: NSColor(white: 0, alpha: 0.55).cgColor
        )
    }
    cg.setLineWidth(cardRect.width * 0.036)
    cg.setLineCap(.round)
    cg.setStrokeColor(NSColor(srgbRed: 0.98, green: 0.98, blue: 0.99, alpha: 1.0).cgColor)
    cg.move(to: tail)
    cg.addLine(to: tip)
    cg.strokePath()
    cg.restoreGState()

    // 5. Center pivot hub (dark ring + bright core)
    let outerHub = cardRect.width * 0.062
    let innerHub = cardRect.width * 0.026
    cg.setFillColor(NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 1.0).cgColor)
    cg.fillEllipse(in: CGRect(x: center.x - outerHub, y: center.y - outerHub, width: outerHub * 2, height: outerHub * 2))
    cg.setFillColor(NSColor(srgbRed: 0.10, green: 0.11, blue: 0.13, alpha: 1.0).cgColor)
    cg.fillEllipse(in: CGRect(x: center.x - innerHub, y: center.y - innerHub, width: innerHub * 2, height: innerHub * 2))

    cg.restoreGState() // end squircle clip
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let args = CommandLine.arguments
let outDir = args.count > 1 ? args[1] : "."
let iconsetDir = (outDir as NSString).appendingPathComponent("AppIcon.iconset")
let fm = FileManager.default
try? fm.removeItem(atPath: iconsetDir)
try fm.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)

let specs: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for spec in specs {
    let rep = makeIconBitmap(size: spec.px)
    let data = rep.representation(using: .png, properties: [:])!
    let path = (iconsetDir as NSString).appendingPathComponent(spec.name)
    try data.write(to: URL(fileURLWithPath: path))
    if spec.px == 512 && spec.name == "icon_512x512.png" {
        let previewPath = (outDir as NSString).appendingPathComponent("AppIcon-preview.png")
        try data.write(to: URL(fileURLWithPath: previewPath))
    }
}

print("Generated iconset at \(iconsetDir)")
