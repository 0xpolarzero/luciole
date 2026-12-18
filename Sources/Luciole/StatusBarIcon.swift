import AppKit
import LucioleCore

/// Renders ultra-crisp, cached 18x18pt vector icons for the macOS menu bar.
/// - AC Awake (on AC): bespoke glowing Luciole (firefly) template icon with subtle light rays.
/// - AC Awake (on battery, dormant): sleek quiet Luciole outline template icon.
/// - Bag Mode: warm amber glowing Luciole icon — unmistakable in peripheral vision.
/// - Always Sleep: crisp native crescent moon template icon.
@MainActor
enum StatusBarIcon {
    enum Variant: Hashable {
        case lucioleLit
        case lucioleDormant
        case bagModeActive
        case alwaysSleep
        case needsSetup
    }

    private static var cache: [Variant: NSImage] = [:]

    static func icon(mode: LucioleMode, snapshot: PowerSnapshot, isHelperReady: Bool) -> NSImage {
        let variant: Variant
        if !isHelperReady {
            variant = .needsSetup
        } else {
            switch mode {
            case .acAwake:
                variant = (snapshot.powerSource == .ac) ? .lucioleLit : .lucioleDormant
            case .bagMode:
                variant = .bagModeActive
            case .alwaysSleep:
                variant = .alwaysSleep
            }
        }

        if let existing = cache[variant] {
            return existing
        }

        let image = makeIcon(for: variant)
        cache[variant] = image
        return image
    }

    private static func makeIcon(for variant: Variant) -> NSImage {
        switch variant {
        case .lucioleLit:
            return renderLuciole(lit: true, amberAccent: false)
        case .lucioleDormant:
            return renderLuciole(lit: false, amberAccent: false)
        case .bagModeActive:
            return renderLuciole(lit: true, amberAccent: true)
        case .alwaysSleep:
            let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
            if let sym = NSImage(systemSymbolName: "moon.fill", accessibilityDescription: "Veille totale")?
                .withSymbolConfiguration(config) {
                sym.isTemplate = true
                return sym
            }
            return renderLuciole(lit: false, amberAccent: false)
        case .needsSetup:
            let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .semibold)
                .applying(.init(paletteColors: [NSColor.systemOrange]))
            if let sym = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Configuration requise")?
                .withSymbolConfiguration(config) {
                sym.isTemplate = false
                return sym
            }
            return renderLuciole(lit: false, amberAccent: true)
        }
    }

    /// Bespoke minimalist geometric firefly ("Luciole") icon in an 18x18pt coordinate space.
    private static func renderLuciole(lit: Bool, amberAccent: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let primaryColor: NSColor = amberAccent
                ? NSColor(srgbRed: 0.96, green: 0.62, blue: 0.04, alpha: 1.0)
                : NSColor.black

            let secondaryColor: NSColor = amberAccent
                ? NSColor(srgbRed: 0.96, green: 0.62, blue: 0.04, alpha: 0.85)
                : NSColor.black.withAlphaComponent(lit ? 0.92 : 0.62)

            // Soft outer glow halo exclusively in Bag Mode so it stands out effortlessly.
            if amberAccent {
                let haloRect = NSRect(x: 4.0, y: 1.5, width: 10.0, height: 10.0)
                let halo = NSBezierPath(ovalIn: haloRect)
                NSColor(srgbRed: 0.98, green: 0.68, blue: 0.08, alpha: 0.24).setFill()
                halo.fill()
            }

            // Head / thorax capsule (upper center)
            let head = NSBezierPath(roundedRect: NSRect(x: 7.75, y: 11.4, width: 2.5, height: 3.1), xRadius: 1.25, yRadius: 1.25)
            secondaryColor.setFill()
            head.fill()

            // Swept-back delicate wings meeting cleanly at thorax center (9.0, 12.1)
            let leftWing = NSBezierPath()
            leftWing.move(to: NSPoint(x: 9.0, y: 12.1))
            leftWing.curve(
                to: NSPoint(x: 2.2, y: 9.7),
                controlPoint1: NSPoint(x: 5.8, y: 14.4),
                controlPoint2: NSPoint(x: 2.0, y: 12.5)
            )
            leftWing.curve(
                to: NSPoint(x: 9.0, y: 12.1),
                controlPoint1: NSPoint(x: 2.8, y: 7.9),
                controlPoint2: NSPoint(x: 6.4, y: 9.3)
            )
            leftWing.close()

            let rightWing = NSBezierPath()
            rightWing.move(to: NSPoint(x: 9.0, y: 12.1))
            rightWing.curve(
                to: NSPoint(x: 15.8, y: 9.7),
                controlPoint1: NSPoint(x: 12.2, y: 14.4),
                controlPoint2: NSPoint(x: 16.0, y: 12.5)
            )
            rightWing.curve(
                to: NSPoint(x: 9.0, y: 12.1),
                controlPoint1: NSPoint(x: 15.2, y: 7.9),
                controlPoint2: NSPoint(x: 11.6, y: 9.3)
            )
            rightWing.close()

            if lit {
                secondaryColor.withAlphaComponent(amberAccent ? 0.78 : 0.85).setFill()
                leftWing.fill()
                rightWing.fill()
            } else {
                secondaryColor.setStroke()
                leftWing.lineWidth = 1.15
                rightWing.lineWidth = 1.15
                leftWing.lineJoinStyle = .round
                rightWing.lineJoinStyle = .round
                leftWing.stroke()
                rightWing.stroke()
            }

            // Luminous lantern abdomen (lower teardrop)
            let lanternRect = NSRect(x: 6.75, y: 4.4, width: 4.5, height: 6.2)
            let lantern = NSBezierPath(ovalIn: lanternRect)
            if lit {
                primaryColor.setFill()
                lantern.fill()

                // Three subtle bioluminescent micro-rays radiating beneath the lantern
                let rays = NSBezierPath()
                rays.lineWidth = 1.2
                rays.lineCapStyle = .round
                // Bottom center ray
                rays.move(to: NSPoint(x: 9.0, y: 2.9))
                rays.line(to: NSPoint(x: 9.0, y: 1.5))
                // Bottom-left ray
                rays.move(to: NSPoint(x: 5.6, y: 4.2))
                rays.line(to: NSPoint(x: 4.5, y: 3.1))
                // Bottom-right ray
                rays.move(to: NSPoint(x: 12.4, y: 4.2))
                rays.line(to: NSPoint(x: 13.5, y: 3.1))
                primaryColor.setStroke()
                rays.stroke()
            } else {
                secondaryColor.setStroke()
                lantern.lineWidth = 1.25
                lantern.stroke()
            }

            return true
        }
        image.isTemplate = !amberAccent
        return image
    }
}
