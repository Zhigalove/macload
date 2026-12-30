import AppKit
import MacLoadCore

/// Renders the compact two-row text menu bar mode:
/// small metric labels on top, large color-coded percentages underneath.
enum MetricsTextIcon {
    private static let labelFontSize: CGFloat = 7.2
    private static let valueFontSize: CGFloat = 11.4
    private static let horizontalPadding: CGFloat = 1.0
    private static let columnGap: CGFloat = 5.5

    static func image(snapshot: SystemSnapshot, isDarkBar: Bool) -> NSImage {
        let metrics = snapshot.menuBarMetrics
        let height = max(NSStatusBar.system.thickness, 22)

        let labelFont = NSFont.systemFont(ofSize: labelFontSize, weight: .medium)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: valueFontSize, weight: .semibold)

        let labelAttrs: [NSAttributedString.Key: Any] = [.font: labelFont]
        let valueAttrs: [NSAttributedString.Key: Any] = [.font: valueFont]

        // Fixed column widths (sized for "100%" and the labels) keep the item from jittering.
        let maxValueWidth = ("100%" as NSString).size(withAttributes: valueAttrs).width
        let columnWidths: [CGFloat] = metrics.map { metric in
            let labelWidth = (metric.label as NSString).size(withAttributes: labelAttrs).width
            return ceil(max(labelWidth, maxValueWidth))
        }
        let contentWidth = columnWidths.reduce(0, +)
            + columnGap * CGFloat(max(columnWidths.count - 1, 0))
            + horizontalPadding * 2
        let size = NSSize(width: ceil(contentWidth), height: height)

        let image = NSImage(size: size, flipped: false) { _ in
            let labelLineHeight = labelFont.ascender - labelFont.descender
            let valueLineHeight = valueFont.ascender - valueFont.descender
            let verticalSlack = max(height - labelLineHeight - valueLineHeight, 0)
            let topInset = verticalSlack * 0.6

            var x = horizontalPadding
            for (index, metric) in metrics.enumerated() {
                let width = columnWidths[index]
                let valueColor = color(for: metric.level, isDarkBar: isDarkBar, isLabel: false)
                let labelColor = color(for: metric.level, isDarkBar: isDarkBar, isLabel: true)

                let label = metric.label as NSString
                let labelAttrs: [NSAttributedString.Key: Any] = [
                    .font: labelFont,
                    .foregroundColor: labelColor
                ]
                label.draw(
                    at: NSPoint(
                        x: x,
                        y: height - topInset - labelLineHeight
                    ),
                    withAttributes: labelAttrs
                )

                let value = "\(metric.percent)%" as NSString
                let valueAttrs: [NSAttributedString.Key: Any] = [
                    .font: valueFont,
                    .foregroundColor: valueColor
                ]
                let valueY = (height - labelLineHeight - topInset - valueLineHeight) / 2
                value.draw(
                    at: NSPoint(
                        x: x,
                        y: max(valueY, 0)
                    ),
                    withAttributes: valueAttrs
                )

                x += width + columnGap
            }
            return true
        }

        image.isTemplate = false
        return image
    }

    static func color(for level: LoadLevel, isDarkBar: Bool, isLabel: Bool) -> NSColor {
        let alpha: CGFloat = isLabel ? 0.72 : 1.0
        switch level {
        case .normal:
            let base: NSColor = isDarkBar ? .white : .black
            return base.withAlphaComponent(isLabel ? (isDarkBar ? 0.62 : 0.55) : (isDarkBar ? 0.95 : 0.85))
        case .elevated:
            let rgb: (CGFloat, CGFloat, CGFloat) = isDarkBar
                ? (1.0, 0.84, 0.04)
                : (0.82, 0.56, 0.0)
            return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha)
        case .critical:
            let rgb: (CGFloat, CGFloat, CGFloat) = isDarkBar
                ? (1.0, 0.27, 0.23)
                : (0.88, 0.16, 0.14)
            return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha)
        }
    }
}
