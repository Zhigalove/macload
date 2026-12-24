import AppKit
import MacLoadCore

enum SpeedometerIcon {
    /// Draws a crisp, minimalist 18×18pt macOS menu bar speedometer icon
    /// based on the exact diameter and vertical center of standard circular
    /// SF Symbol tray icons (like the Play-in-circle glyph), gently opened at the bottom.
    /// - Normal: template image (crisp white on dark menu bar, adapts to light menu bar).
    /// - Elevated: warm amber/yellow (darker amber on light menu bars for contrast).
    /// - Critical: vivid red.
    static func image(load: Double, level: LoadLevel, isDarkBar: Bool = true) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let clampedLoad = min(max(load, 0), 1)

        let image = NSImage(size: size, flipped: false) { _ in
            let center = NSPoint(x: size.width / 2.0, y: size.height / 2.0)
            let radius: CGFloat = 6.9
            let startAngle: CGFloat = 228 // bottom-left (degrees, CCW from +X)
            let endAngle: CGFloat = -48   // bottom-right
            let totalSweep: CGFloat = 276 // gentle bottom opening on the full circle

            let mainColor: NSColor
            let trackColor: NSColor

            switch level {
            case .normal:
                mainColor = .black // template image tints automatically (white on dark bar)
                trackColor = NSColor.black.withAlphaComponent(0.30)
            case .elevated:
                mainColor = isDarkBar
                    ? NSColor(srgbRed: 1.0, green: 0.84, blue: 0.04, alpha: 1.0)
                    : NSColor(srgbRed: 0.82, green: 0.56, blue: 0.0, alpha: 1.0)
                trackColor = mainColor.withAlphaComponent(0.28)
            case .critical:
                mainColor = isDarkBar
                    ? NSColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: 1.0)
                    : NSColor(srgbRed: 0.88, green: 0.16, blue: 0.14, alpha: 1.0)
                trackColor = mainColor.withAlphaComponent(0.30)
            }

            // 1. Background speedometer arc (same outer circle as Play-in-circle)
            let track = NSBezierPath()
            track.lineWidth = 1.65
            track.lineCapStyle = .round
            track.appendArc(withCenter: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
            trackColor.setStroke()
            track.stroke()

            // 2. Active filled arc proportional to load
            if clampedLoad > 0.02 {
                let valueAngle = startAngle - CGFloat(clampedLoad) * totalSweep
                let active = NSBezierPath()
                active.lineWidth = 1.65
                active.lineCapStyle = .round
                active.appendArc(withCenter: center, radius: radius, startAngle: startAngle, endAngle: valueAngle, clockwise: true)
                mainColor.setStroke()
                active.stroke()
            }

            // 3. Minimal needle anchored at the exact circle center
            let needleAngleDeg = startAngle - CGFloat(clampedLoad) * totalSweep
            let rad = needleAngleDeg * .pi / 180.0
            let needleLength: CGFloat = 4.9
            let tip = NSPoint(
                x: center.x + cos(rad) * needleLength,
                y: center.y + sin(rad) * needleLength
            )
            let needle = NSBezierPath()
            needle.lineWidth = 1.5
            needle.lineCapStyle = .round
            needle.move(to: center)
            needle.line(to: tip)
            mainColor.setStroke()
            needle.stroke()

            // 4. Center pivot dot
            let dotRadius: CGFloat = 1.35
            let dot = NSBezierPath(
                ovalIn: NSRect(
                    x: center.x - dotRadius,
                    y: center.y - dotRadius,
                    width: dotRadius * 2,
                    height: dotRadius * 2
                )
            )
            mainColor.setFill()
            dot.fill()

            return true
        }

        image.isTemplate = (level == .normal)
        return image
    }
}
