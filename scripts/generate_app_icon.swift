#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders a crisp Apple-HIG macOS app icon for "Lock Widgets Studio"
// Dark obsidian glass squircle + subtle aurora cyan/emerald/violet luminescence
// + frosted Bento lock-screen widget cards + stylized central lock silhouette.

func drawIcon(size: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        img.unlockFocus()
        return img
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let cs = CGColorSpaceCreateDeviceRGB()
    let s = size

    // macOS HIG icon canvas margin (~10% inset for drop shadow breathing room)
    let inset = s * 0.088
    let iconRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = iconRect.width * 0.228

    // Soft outer drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.032, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.42))
    let bgPath = CGPath(roundedRect: iconRect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    ctx.addPath(bgPath)
    ctx.setFillColor(CGColor(red: 0.05, green: 0.07, blue: 0.13, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    // 1. Deep obsidian-midnight base gradient
    let baseGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.04, green: 0.06, blue: 0.13, alpha: 1.0),
            CGColor(red: 0.07, green: 0.11, blue: 0.21, alpha: 1.0),
            CGColor(red: 0.04, green: 0.08, blue: 0.15, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(
        baseGrad,
        start: CGPoint(x: iconRect.minX, y: iconRect.maxY),
        end: CGPoint(x: iconRect.maxX, y: iconRect.minY),
        options: []
    )

    // 2. Luminous aurora blobs (Cyan top-left, Indigo top-right, Emerald bottom-right)
    func drawRadialGlow(center: CGPoint, radius: CGFloat, color: (CGFloat, CGFloat, CGFloat, CGFloat)) {
        let g = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(red: color.0, green: color.1, blue: color.2, alpha: color.3),
                CGColor(red: color.0, green: color.1, blue: color.2, alpha: 0.0)
            ] as CFArray,
            locations: [0.0, 1.0]
        )!
        ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    drawRadialGlow(
        center: CGPoint(x: iconRect.minX + iconRect.width * 0.24, y: iconRect.maxY - iconRect.height * 0.22),
        radius: iconRect.width * 0.62,
        color: (0.14, 0.72, 0.96, 0.58) // Cyan
    )
    drawRadialGlow(
        center: CGPoint(x: iconRect.maxX - iconRect.width * 0.20, y: iconRect.maxY - iconRect.height * 0.28),
        radius: iconRect.width * 0.58,
        color: (0.45, 0.34, 0.96, 0.52) // Indigo/Violet
    )
    drawRadialGlow(
        center: CGPoint(x: iconRect.maxX - iconRect.width * 0.26, y: iconRect.minY + iconRect.height * 0.22),
        radius: iconRect.width * 0.52,
        color: (0.10, 0.84, 0.62, 0.44) // Emerald
    )

    // 3. Subtle ultrawide horizon / desktop glass reflection sheen
    let sheenGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.16),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.03),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 0.45, 1.0]
    )!
    ctx.drawLinearGradient(
        sheenGrad,
        start: CGPoint(x: iconRect.midX, y: iconRect.maxY),
        end: CGPoint(x: iconRect.midX, y: iconRect.midY),
        options: []
    )

    // 4. Stylized Frosted Bento Widget Cards (bottom-left & bottom-right + top micro pill)
    func drawGlassCard(_ rect: CGRect, radius: CGFloat, accent: (CGFloat, CGFloat, CGFloat), fillAlpha: CGFloat = 0.16) {
        let p = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.addPath(p)
        ctx.clip()

        // Frosted dark-tint fill
        ctx.setFillColor(CGColor(red: 0.05, green: 0.09, blue: 0.16, alpha: 0.48))
        ctx.fill(rect)

        let cardGrad = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(red: accent.0, green: accent.1, blue: accent.2, alpha: fillAlpha * 1.45),
                CGColor(red: 1, green: 1, blue: 1, alpha: fillAlpha * 0.35)
            ] as CFArray,
            locations: [0.0, 1.0]
        )!
        ctx.drawLinearGradient(cardGrad, start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY), options: [])
        ctx.restoreGState()

        // Crisp 1px glass edge highlight
        ctx.saveGState()
        ctx.addPath(p)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.34))
        ctx.setLineWidth(max(1.0, s * 0.0045))
        ctx.strokePath()
        ctx.restoreGState()
    }

    let w = iconRect.width
    let h = iconRect.height
    let ox = iconRect.minX
    let oy = iconRect.minY

    // Bottom-left Bento card (Clock + Weather bars)
    let leftCard = CGRect(x: ox + w * 0.11, y: oy + h * 0.125, width: w * 0.365, height: h * 0.275)
    drawGlassCard(leftCard, radius: w * 0.055, accent: (0.22, 0.78, 0.98), fillAlpha: 0.24)

    // Mini visual details inside left card (clock digits bar + 2 weather lines)
    ctx.setFillColor(CGColor(red: 0.95, green: 0.98, blue: 1.0, alpha: 0.92))
    let bar1 = CGRect(x: leftCard.minX + leftCard.width * 0.14, y: leftCard.maxY - leftCard.height * 0.38, width: leftCard.width * 0.52, height: leftCard.height * 0.17)
    ctx.addPath(CGPath(roundedRect: bar1, cornerWidth: bar1.height * 0.5, cornerHeight: bar1.height * 0.5, transform: nil))
    ctx.fillPath()

    ctx.setFillColor(CGColor(red: 0.35, green: 0.85, blue: 1.0, alpha: 0.85))
    let bar2 = CGRect(x: leftCard.minX + leftCard.width * 0.14, y: leftCard.minY + leftCard.height * 0.23, width: leftCard.width * 0.72, height: leftCard.height * 0.12)
    ctx.addPath(CGPath(roundedRect: bar2, cornerWidth: bar2.height * 0.5, cornerHeight: bar2.height * 0.5, transform: nil))
    ctx.fillPath()

    // Bottom-right Bento card (Spotify / Live Telemetry pulse)
    let rightCard = CGRect(x: ox + w * 0.525, y: oy + h * 0.125, width: w * 0.365, height: h * 0.275)
    drawGlassCard(rightCard, radius: w * 0.055, accent: (0.16, 0.88, 0.62), fillAlpha: 0.26)

    // Glowing green album dot + progress bar inside right card
    let dotR = rightCard.height * 0.22
    let dotRect = CGRect(x: rightCard.minX + rightCard.width * 0.13, y: rightCard.maxY - rightCard.height * 0.52, width: dotR * 1.4, height: dotR * 1.4)
    ctx.setFillColor(CGColor(red: 0.18, green: 0.90, blue: 0.58, alpha: 0.95))
    ctx.addPath(CGPath(roundedRect: dotRect, cornerWidth: dotR * 0.35, cornerHeight: dotR * 0.35, transform: nil))
    ctx.fillPath()

    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.88))
    let rBar1 = CGRect(x: dotRect.maxX + rightCard.width * 0.08, y: dotRect.midY + dotRect.height * 0.06, width: rightCard.width * 0.44, height: rightCard.height * 0.11)
    ctx.addPath(CGPath(roundedRect: rBar1, cornerWidth: rBar1.height * 0.5, cornerHeight: rBar1.height * 0.5, transform: nil))
    ctx.fillPath()

    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.45))
    let rBar2 = CGRect(x: dotRect.maxX + rightCard.width * 0.08, y: dotRect.minY + dotRect.height * 0.06, width: rightCard.width * 0.30, height: rightCard.height * 0.09)
    ctx.addPath(CGPath(roundedRect: rBar2, cornerWidth: rBar2.height * 0.5, cornerHeight: rBar2.height * 0.5, transform: nil))
    ctx.fillPath()

    // Progress slider at bottom of right card
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.24))
    let progBg = CGRect(x: rightCard.minX + rightCard.width * 0.13, y: rightCard.minY + rightCard.height * 0.18, width: rightCard.width * 0.74, height: rightCard.height * 0.085)
    ctx.addPath(CGPath(roundedRect: progBg, cornerWidth: progBg.height * 0.5, cornerHeight: progBg.height * 0.5, transform: nil))
    ctx.fillPath()
    ctx.setFillColor(CGColor(red: 0.24, green: 0.94, blue: 0.66, alpha: 0.95))
    let progFg = CGRect(x: progBg.minX, y: progBg.minY, width: progBg.width * 0.64, height: progBg.height)
    ctx.addPath(CGPath(roundedRect: progFg, cornerWidth: progFg.height * 0.5, cornerHeight: progFg.height * 0.5, transform: nil))
    ctx.fillPath()

    // 5. Center Hero Lock Emblem (Floating luminous frosted lock)
    let lockCenterX = ox + w * 0.5
    let lockBodyW = w * 0.34
    let lockBodyH = h * 0.245
    let lockBodyY = oy + h * 0.47
    let lockBodyRect = CGRect(x: lockCenterX - lockBodyW / 2, y: lockBodyY, width: lockBodyW, height: lockBodyH)

    // Shackle arch above lock body
    let shackleW = lockBodyW * 0.54
    let shackleH = lockBodyH * 0.72
    let shackleLineW = w * 0.048
    let shacklePath = CGMutablePath()
    let shackleLeftX = lockCenterX - shackleW / 2
    let shackleRightX = lockCenterX + shackleW / 2
    let shackleBaseY = lockBodyRect.maxY - shackleLineW * 0.15
    let shackleArchCenterY = shackleBaseY + shackleH * 0.46
    shacklePath.move(to: CGPoint(x: shackleLeftX, y: shackleBaseY))
    shacklePath.addLine(to: CGPoint(x: shackleLeftX, y: shackleArchCenterY))
    shacklePath.addArc(center: CGPoint(x: lockCenterX, y: shackleArchCenterY), radius: shackleW / 2, startAngle: .pi, endAngle: 0, clockwise: true)
    shacklePath.addLine(to: CGPoint(x: shackleRightX, y: shackleBaseY))

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.025, color: CGColor(red: 0.15, green: 0.85, blue: 1.0, alpha: 0.45))
    ctx.addPath(shacklePath)
    ctx.setStrokeColor(CGColor(red: 0.88, green: 0.96, blue: 1.0, alpha: 0.95))
    ctx.setLineWidth(shackleLineW)
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // Lock body with bright frosted metallic gradient
    let lockPath = CGPath(roundedRect: lockBodyRect, cornerWidth: w * 0.068, cornerHeight: w * 0.068, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.015), blur: s * 0.032, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.48))
    ctx.addPath(lockPath)
    ctx.setFillColor(CGColor(red: 0.94, green: 0.97, blue: 1.0, alpha: 0.95))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(lockPath)
    ctx.clip()
    let lockGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.98, green: 0.99, blue: 1.0, alpha: 0.98),
            CGColor(red: 0.78, green: 0.91, blue: 0.99, alpha: 0.94),
            CGColor(red: 0.64, green: 0.84, blue: 0.96, alpha: 0.92)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(lockGrad, start: CGPoint(x: lockBodyRect.minX, y: lockBodyRect.maxY), end: CGPoint(x: lockBodyRect.maxX, y: lockBodyRect.minY), options: [])
    ctx.restoreGState()

    // Lock keyhole (deep obsidian + cyan inner rim)
    let keyDotR = lockBodyH * 0.16
    let keyDotCenter = CGPoint(x: lockCenterX, y: lockBodyRect.midY + lockBodyH * 0.08)
    ctx.setFillColor(CGColor(red: 0.06, green: 0.12, blue: 0.24, alpha: 0.96))
    ctx.addEllipse(in: CGRect(x: keyDotCenter.x - keyDotR, y: keyDotCenter.y - keyDotR, width: keyDotR * 2, height: keyDotR * 2))
    ctx.fillPath()

    let keyStemW = keyDotR * 0.92
    let keyStemH = lockBodyH * 0.28
    let keyStem = CGRect(x: lockCenterX - keyStemW / 2, y: keyDotCenter.y - keyStemH, width: keyStemW, height: keyStemH)
    ctx.addPath(CGPath(roundedRect: keyStem, cornerWidth: keyStemW * 0.4, cornerHeight: keyStemW * 0.4, transform: nil))
    ctx.fillPath()

    // 6. Outer glass rim stroke on main squircle
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28))
    ctx.setLineWidth(max(1.5, s * 0.008))
    ctx.strokePath()
    ctx.restoreGState()

    img.unlockFocus()
    return img
}

func savePNG(_ img: NSImage, to url: URL, px: Int) throws {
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
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(x: 0, y: 0, width: px, height: px), from: .zero, operation: .copy, fraction: 1.0)
    NSGraphicsContext.restoreGraphicsState()
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    try data.write(to: url)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let iconsetDir = outDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

let master = drawIcon(size: 1024)
try savePNG(master, to: outDir.appendingPathComponent("Logo.png"), px: 512)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in specs {
    try savePNG(drawIcon(size: CGFloat(px)), to: iconsetDir.appendingPathComponent(name), px: px)
}
print("Generated iconset & Logo.png at \(outDir.path)")
