#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders a crisp Apple-grade macOS App Icon for Luciole and packs it directly into an .icns file.
func renderIcon(size px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: px, height: px)

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    let s = CGFloat(px)

    // Standard macOS icon squircle inset (~9.8% margin)
    let inset = s * 0.098
    let tileRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = tileRect.width * 0.225
    let tilePath = CGPath(roundedRect: tileRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft ambient shadow beneath squircle
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.016),
        blur: s * 0.032,
        color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.36)
    )
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(srgbRed: 0.04, green: 0.06, blue: 0.13, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip all interior artwork to the squircle
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // Deep midnight-indigo vertical gradient
    let bgColors = [
        CGColor(srgbRed: 0.075, green: 0.105, blue: 0.215, alpha: 1.0),
        CGColor(srgbRed: 0.045, green: 0.065, blue: 0.145, alpha: 1.0),
        CGColor(srgbRed: 0.025, green: 0.035, blue: 0.088, alpha: 1.0)
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: s * 0.5, y: tileRect.maxY),
            end: CGPoint(x: s * 0.5, y: tileRect.minY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    // Wide bioluminescent warm amber aura centered on the lantern
    let lanternCenter = CGPoint(x: s * 0.5, y: s * 0.385)
    let auraColors = [
        CGColor(srgbRed: 1.00, green: 0.82, blue: 0.25, alpha: 0.58),
        CGColor(srgbRed: 0.98, green: 0.58, blue: 0.06, alpha: 0.24),
        CGColor(srgbRed: 0.94, green: 0.42, blue: 0.02, alpha: 0.00)
    ] as CFArray
    if let auraGrad = CGGradient(colorsSpace: colorSpace, colors: auraColors, locations: [0.0, 0.40, 1.0]) {
        ctx.drawRadialGradient(
            auraGrad,
            startCenter: lanternCenter,
            startRadius: 0,
            endCenter: lanternCenter,
            endRadius: s * 0.39,
            options: [.drawsBeforeStartLocation]
        )
    }

    // Graceful swept-back translucent wings (teardrop leaf profile meeting cleanly at thorax)
    func drawWing(sign: CGFloat) {
        let wing = CGMutablePath()
        let root = CGPoint(x: s * 0.5, y: s * 0.595)
        let tip = CGPoint(x: s * (0.5 + sign * 0.275), y: s * 0.485)
        wing.move(to: root)
        wing.addCurve(
            to: tip,
            control1: CGPoint(x: s * (0.5 + sign * 0.145), y: s * 0.705),
            control2: CGPoint(x: s * (0.5 + sign * 0.295), y: s * 0.610)
        )
        wing.addCurve(
            to: root,
            control1: CGPoint(x: s * (0.5 + sign * 0.245), y: s * 0.395),
            control2: CGPoint(x: s * (0.5 + sign * 0.105), y: s * 0.455)
        )
        wing.closeSubpath()

        ctx.saveGState()
        ctx.addPath(wing)
        ctx.clip()

        let wingColors = [
            CGColor(srgbRed: 0.90, green: 0.95, blue: 1.00, alpha: 0.36),
            CGColor(srgbRed: 0.68, green: 0.78, blue: 0.96, alpha: 0.14)
        ] as CFArray
        if let wingGrad = CGGradient(colorsSpace: colorSpace, colors: wingColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                wingGrad,
                start: CGPoint(x: s * 0.5, y: s * 0.68),
                end: CGPoint(x: s * (0.5 + sign * 0.28), y: s * 0.43),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(wing)
        ctx.setStrokeColor(CGColor(srgbRed: 0.94, green: 0.97, blue: 1.00, alpha: 0.42))
        ctx.setLineWidth(max(0.75, s * 0.0075))
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }
    drawWing(sign: -1)
    drawWing(sign: 1)

    // Sleek upper thorax + head capsule (clean dark-silver silhouette bridging wings & lantern)
    let thoraxRect = CGRect(x: s * 0.448, y: s * 0.555, width: s * 0.104, height: s * 0.120)
    let thoraxPath = CGPath(roundedRect: thoraxRect, cornerWidth: s * 0.052, cornerHeight: s * 0.052, transform: nil)
    ctx.saveGState()
    ctx.addPath(thoraxPath)
    ctx.clip()
    let thoraxColors = [
        CGColor(srgbRed: 0.92, green: 0.95, blue: 1.00, alpha: 0.96),
        CGColor(srgbRed: 0.64, green: 0.71, blue: 0.84, alpha: 0.95)
    ] as CFArray
    if let thoraxGrad = CGGradient(colorsSpace: colorSpace, colors: thoraxColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            thoraxGrad,
            start: CGPoint(x: s * 0.5, y: thoraxRect.maxY),
            end: CGPoint(x: s * 0.5, y: thoraxRect.minY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
    ctx.restoreGState()

    // Glowing golden-amber lantern abdomen (teardrop oval with warm glow shadow)
    let lanternRect = CGRect(x: s * 0.405, y: s * 0.268, width: s * 0.190, height: s * 0.295)
    ctx.saveGState()
    ctx.setShadow(
        offset: .zero,
        blur: s * 0.055,
        color: CGColor(srgbRed: 1.00, green: 0.72, blue: 0.12, alpha: 0.75)
    )
    ctx.setFillColor(CGColor(srgbRed: 1.00, green: 0.76, blue: 0.16, alpha: 1.0))
    ctx.fillEllipse(in: lanternRect)
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addEllipse(in: lanternRect)
    ctx.clip()
    let lanternColors = [
        CGColor(srgbRed: 1.00, green: 0.98, blue: 0.86, alpha: 1.0),
        CGColor(srgbRed: 1.00, green: 0.80, blue: 0.24, alpha: 1.0),
        CGColor(srgbRed: 0.95, green: 0.52, blue: 0.04, alpha: 1.0)
    ] as CFArray
    if let lanternGrad = CGGradient(colorsSpace: colorSpace, colors: lanternColors, locations: [0.0, 0.52, 1.0]) {
        ctx.drawRadialGradient(
            lanternGrad,
            startCenter: CGPoint(x: s * 0.5, y: s * 0.42),
            startRadius: 0,
            endCenter: CGPoint(x: s * 0.5, y: s * 0.39),
            endRadius: s * 0.165,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
    ctx.restoreGState()

    // Subtle glass specular rim on squircle edge
    ctx.addPath(tilePath)
    ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.15))
    ctx.setLineWidth(max(1.0, s * 0.011))
    ctx.strokePath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

func writeICNS(to url: URL) throws {
    // Standard Apple PNG-backed ICNS icon types (16px through 1024px)
    let entries: [(String, Int)] = [
        ("icp4", 16),
        ("icp5", 32),
        ("icp6", 64),
        ("ic07", 128),
        ("ic08", 256),
        ("ic09", 512),
        ("ic10", 1024),
        ("ic11", 32),   // 16x16@2x
        ("ic12", 64),   // 32x32@2x
        ("ic13", 256),  // 128x128@2x
        ("ic14", 512)   // 256x256@2x
    ]

    var pngCache: [Int: Data] = [:]
    var body = Data()

    for (fourCC, size) in entries {
        let png: Data
        if let cached = pngCache[size] {
            png = cached
        } else {
            let rep = renderIcon(size: size)
            guard let encoded = rep.representation(using: .png, properties: [:]) else {
                throw NSError(domain: "LucioleIcon", code: 1)
            }
            pngCache[size] = encoded
            png = encoded
        }

        body.append(contentsOf: fourCC.utf8)
        appendUInt32BE(&body, UInt32(8 + png.count))
        body.append(png)
    }

    var fileData = Data()
    fileData.append(contentsOf: "icns".utf8)
    appendUInt32BE(&fileData, UInt32(8 + body.count))
    fileData.append(body)

    try fileData.write(to: url)
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate_icon.swift <output.icns> [preview.png]\n", stderr)
    exit(1)
}

let outURL = URL(fileURLWithPath: args[1])
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try writeICNS(to: outURL)

if args.count >= 3 {
    let previewURL = URL(fileURLWithPath: args[2])
    let rep = renderIcon(size: 512)
    if let png = rep.representation(using: .png, properties: [:]) {
        try png.write(to: previewURL)
    }
}
