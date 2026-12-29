import AppKit
import CoreGraphics
import SwiftUI

/// Extracts rich, vibrant accent colors from album artwork (for Spotify adaptive tinted glass)
/// and maps weather conditions + time-of-day to cohesive atmospheric glass tints.
enum DominantColorExtractor {
    struct AdaptivePalette: Equatable {
        var primary: Color
        var secondary: Color
        var highlight: Color

        static let defaultSpotify = AdaptivePalette(
            primary: Color(red: 0.11, green: 0.72, blue: 0.42),
            secondary: Color(red: 0.07, green: 0.28, blue: 0.22),
            highlight: Color(red: 0.28, green: 0.90, blue: 0.56)
        )

        static let defaultWeather = AdaptivePalette(
            primary: Color(red: 0.26, green: 0.56, blue: 0.92),
            secondary: Color(red: 0.12, green: 0.24, blue: 0.46),
            highlight: Color(red: 0.54, green: 0.78, blue: 1.0)
        )
    }

    /// Downscales an NSImage to a tiny 24x24 RGBA buffer and picks the most vibrant dominant hue,
    /// avoiding washed-out greys/near-blacks so the adaptive frosted glass always glows cleanly.
    static func extract(from image: NSImage) -> AdaptivePalette {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return .defaultSpotify
        }

        let size = 24
        let bytesPerPixel = 4
        let bytesPerRow = size * bytesPerPixel
        var raw = [UInt8](repeating: 0, count: size * size * bytesPerPixel)

        guard let ctx = CGContext(
            data: &raw,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            return .defaultSpotify
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        // Bucket hues into 18 bins (20 degrees each), weighted by saturation & mid-brightness.
        struct Bucket {
            var weight: Double = 0
            var r: Double = 0
            var g: Double = 0
            var b: Double = 0
        }

        var buckets = Array(repeating: Bucket(), count: 18)
        var fallbackR = 0.0, fallbackG = 0.0, fallbackB = 0.0, fallbackCount = 0.0

        for i in stride(from: 0, to: raw.count, by: 4) {
            let a = Double(raw[i + 3]) / 255.0
            if a < 0.5 { continue }

            let r = Double(raw[i]) / 255.0
            let g = Double(raw[i + 1]) / 255.0
            let b = Double(raw[i + 2]) / 255.0

            fallbackR += r; fallbackG += g; fallbackB += b; fallbackCount += 1

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let sat = maxC > 0 ? (delta / maxC) : 0
            let lum = 0.299 * r + 0.587 * g + 0.114 * b

            // Skip near-black, near-white, and dull grey pixels
            if sat < 0.18 || lum < 0.10 || lum > 0.92 { continue }

            var hue: Double = 0
            if delta > 0 {
                if maxC == r {
                    hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
                } else if maxC == g {
                    hue = ((b - r) / delta) + 2
                } else {
                    hue = ((r - g) / delta) + 4
                }
                hue *= 60
                if hue < 0 { hue += 360 }
            }

            let bin = min(17, max(0, Int(hue / 20.0)))
            // Favor saturated mid-tone pixels for rich glass tinting
            let lumScore = 1.0 - abs(lum - 0.52) * 1.4
            let w = (sat * sat) * max(0.2, lumScore)
            buckets[bin].weight += w
            buckets[bin].r += r * w
            buckets[bin].g += g * w
            buckets[bin].b += b * w
        }

        let sorted = buckets.enumerated().sorted { $0.element.weight > $1.element.weight }

        if let best = sorted.first, best.element.weight > 0.25 {
            let pr = best.element.r / best.element.weight
            let pg = best.element.g / best.element.weight
            let pb = best.element.b / best.element.weight

            // Pick a complementary / secondary distinct bucket if available
            var sr = pr * 0.55
            var sg = pg * 0.55
            var sb = pb * 0.55
            if let second = sorted.dropFirst().first(where: { abs($0.offset - best.offset) >= 2 && $0.element.weight > 0.15 }) {
                sr = (second.element.r / second.element.weight) * 0.85
                sg = (second.element.g / second.element.weight) * 0.85
                sb = (second.element.b / second.element.weight) * 0.85
            }

            // Brightened highlight for borders and progress bar
            let hr = min(1.0, pr * 1.28 + 0.12)
            let hg = min(1.0, pg * 1.28 + 0.12)
            let hb = min(1.0, pb * 1.28 + 0.12)

            return AdaptivePalette(
                primary: Color(red: pr, green: pg, blue: pb),
                secondary: Color(red: sr, green: sg, blue: sb),
                highlight: Color(red: hr, green: hg, blue: hb)
            )
        }

        if fallbackCount > 0 {
            let r = max(0.22, min(0.78, fallbackR / fallbackCount))
            let g = max(0.22, min(0.78, fallbackG / fallbackCount))
            let b = max(0.22, min(0.78, fallbackB / fallbackCount))
            return AdaptivePalette(
                primary: Color(red: r, green: g, blue: b),
                secondary: Color(red: r * 0.5, green: g * 0.5, blue: b * 0.5),
                highlight: Color(red: min(1, r + 0.22), green: min(1, g + 0.22), blue: min(1, b + 0.22))
            )
        }

        return .defaultSpotify
    }

    /// Maps WMO weather code + day/night flag into an atmospheric tinted glass palette.
    static func weatherPalette(wmoCode: Int, isDay: Bool) -> AdaptivePalette {
        switch wmoCode {
        case 0, 1: // Clear / Mainly clear
            if isDay {
                return AdaptivePalette(
                    primary: Color(red: 0.94, green: 0.62, blue: 0.22),
                    secondary: Color(red: 0.22, green: 0.46, blue: 0.82),
                    highlight: Color(red: 1.0, green: 0.80, blue: 0.42)
                )
            } else {
                return AdaptivePalette(
                    primary: Color(red: 0.34, green: 0.40, blue: 0.90),
                    secondary: Color(red: 0.14, green: 0.18, blue: 0.46),
                    highlight: Color(red: 0.64, green: 0.72, blue: 1.0)
                )
            }
        case 2, 3: // Partly cloudy / Overcast
            if isDay {
                return AdaptivePalette(
                    primary: Color(red: 0.42, green: 0.58, blue: 0.78),
                    secondary: Color(red: 0.24, green: 0.32, blue: 0.44),
                    highlight: Color(red: 0.70, green: 0.82, blue: 0.96)
                )
            } else {
                return AdaptivePalette(
                    primary: Color(red: 0.30, green: 0.38, blue: 0.58),
                    secondary: Color(red: 0.16, green: 0.20, blue: 0.32),
                    highlight: Color(red: 0.56, green: 0.66, blue: 0.84)
                )
            }
        case 45, 48: // Fog
            return AdaptivePalette(
                primary: Color(red: 0.54, green: 0.62, blue: 0.68),
                secondary: Color(red: 0.26, green: 0.32, blue: 0.36),
                highlight: Color(red: 0.78, green: 0.84, blue: 0.88)
            )
        case 51...67, 80...82: // Drizzle / Rain / Showers
            return AdaptivePalette(
                primary: Color(red: 0.22, green: 0.58, blue: 0.92),
                secondary: Color(red: 0.10, green: 0.28, blue: 0.50),
                highlight: Color(red: 0.48, green: 0.80, blue: 1.0)
            )
        case 71...77, 85, 86: // Snow
            return AdaptivePalette(
                primary: Color(red: 0.62, green: 0.84, blue: 0.98),
                secondary: Color(red: 0.26, green: 0.44, blue: 0.62),
                highlight: Color(red: 0.86, green: 0.95, blue: 1.0)
            )
        case 95...99: // Thunderstorm
            return AdaptivePalette(
                primary: Color(red: 0.56, green: 0.38, blue: 0.92),
                secondary: Color(red: 0.22, green: 0.16, blue: 0.46),
                highlight: Color(red: 0.96, green: 0.82, blue: 0.36)
            )
        default:
            return .defaultWeather
        }
    }
}
