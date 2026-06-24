import AppKit

enum StatusBarIconRenderer {
    static func makeImage(usedRatio: Double, pressure: MemoryPressureLevel) -> NSImage {
        let size = NSSize(width: 12, height: 22)
        let image = NSImage(size: size)

        image.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high

        let bounds = NSRect(origin: .zero, size: size)
        NSColor.clear.setFill()
        bounds.fill()

        let trackRect = NSRect(x: 2.0, y: 2.0, width: 8.0, height: 18.0)
        let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: 3.0, yRadius: 3.0)

        NSColor.separatorColor.withAlphaComponent(0.35).setFill()
        trackPath.fill()

        NSColor.secondaryLabelColor.withAlphaComponent(0.28).setStroke()
        trackPath.lineWidth = 0.75
        trackPath.stroke()

        let clampedRatio = min(max(usedRatio, 0.0), 1.0)
        let fillHeight = max(trackRect.height * clampedRatio, clampedRatio > 0 ? 1.0 : 0.0)
        let fillRect = NSRect(
            x: trackRect.minX + 1.0,
            y: trackRect.minY + 1.0,
            width: trackRect.width - 2.0,
            height: max(fillHeight - 2.0, 0.0)
        )

        if fillRect.height > 0 {
            let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: 2.0, yRadius: 2.0)
            pressure.color.setFill()
            fillPath.fill()
        }

        image.unlockFocus()
        image.isTemplate = false
        image.accessibilityDescription = "Memory pressure"

        return image
    }
}

private extension MemoryPressureLevel {
    var color: NSColor {
        switch self {
        case .normal:
            NSColor.systemGreen
        case .warning:
            NSColor.systemYellow
        case .critical:
            NSColor.systemRed
        }
    }
}
