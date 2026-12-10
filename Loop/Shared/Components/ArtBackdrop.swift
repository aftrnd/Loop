import SwiftUI
import UIKit

// MARK: - Backdrop

/// A photo's colors as a soft mesh across a page, drifting slowly, for type that sits on the art's color rather than
/// on the photo. The backdrop Meridian's friend profiles have, brought over on 2026-12-10: nine colors of the photo,
/// toned for white type, on a 3x3 mesh whose inner points move on waves of different periods, so the motion never
/// visibly repeats. It holds still under Reduce Motion.
struct ArtBackdrop: View {
    /// Nine colors, row-major from the top left
    let colors: [Color]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            MeshGradient(
                width: 3,
                height: 3,
                points: Self.points(at: timeline.date.timeIntervalSinceReferenceDate),
                colors: colors
            )
        }
    }

    /// The mesh's points at `time`: the corners fixed, the edges' middles sliding along their edges (0.22 either way,
    /// 13 to 18s) and the center, the photo's middle color, roaming on a loop of two periods (0.24 either way, 12 and
    /// 15s). Meridian's values, tuned there on 2026-12-04, where half the speed read as static.
    static func points(at time: TimeInterval) -> [SIMD2<Float>] {
        func wave(_ period: Double, _ phase: Double, _ reach: Double = 0.22) -> Float {
            Float(0.5 + reach * sin(time / period * 2 * .pi + phase))
        }
        return [
            [0, 0], [wave(13, 0), 0], [1, 0],
            [0, wave(16, 1.3)], [wave(15, 2.1, 0.24), wave(12, 0.7, 0.24)], [1, wave(18, 3.4)],
            [0, 1], [wave(14, 4.2), 1], [1, 1],
        ]
    }
}

// MARK: - Colors

/// A photo's colors in a 3x3 grid, each the average of its ninth of the photo, a little more saturated so the mesh
/// keeps the photo's character instead of washing toward gray, then toned for white type. Sampled from a small copy of
/// the photo off the main actor, once per photo.
enum ArtColors {
    private static var cache: [URL: [Color]] = [:]

    static func colors(for url: URL) async -> [Color]? {
        if let colors = cache[url] {
            return colors
        }
        // Small enough to average in microseconds, large enough that each ninth is a real average
        let request = ImageRequest(url: url, pointSize: CGSize(width: 30, height: 30), scale: 1, trimsEdges: true)
        guard let image = await ImagePipeline.shared.image(for: request)?.cgImage else { return nil }
        let cells = await Task.detached(priority: .userInitiated) { Self.averages(of: image) }.value
        guard let cells else { return nil }
        let colors = cells.map { Color(uiColor: tone(UIColor(red: $0.x, green: $0.y, blue: $0.z, alpha: 1))) }
        cache[url] = colors
        return colors
    }

    /// The average color of each ninth of `image` (red, green and blue, 0 to 1), row-major from the top left
    private nonisolated static func averages(of image: CGImage) -> [SIMD3<Double>]? {
        let side = 3, cell = 10, width = side * cell
        var pixels = [UInt8](repeating: 0, count: width * width * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: width, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: width))
            return true
        }
        guard drawn else { return nil }
        // The bitmap's memory starts at the image's top row, so row 0 is the top
        var colors: [SIMD3<Double>] = []
        for row in 0..<side {
            for column in 0..<side {
                var red = 0, green = 0, blue = 0
                for y in row * cell..<(row + 1) * cell {
                    for x in column * cell..<(column + 1) * cell {
                        let i = (y * width + x) * 4
                        red += Int(pixels[i])
                        green += Int(pixels[i + 1])
                        blue += Int(pixels[i + 2])
                    }
                }
                let count = Double(cell * cell * 255)
                colors.append(SIMD3(Double(red) / count, Double(green) / count, Double(blue) / count))
            }
        }
        return colors
    }

    /// A photo's color as a page under white type, as Meridian tones a dark profile: saturated a third more, then
    /// its own color with only a highlight dimmed to 0.4 brightness, gaining saturation as it dims so it keeps its
    /// color instead of going gray
    private static func tone(_ color: UIColor) -> UIColor {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        saturation = min(1, saturation * 1.35)
        let ceiling: CGFloat = 0.4
        let dimming = max(1, (brightness / ceiling).squareRoot())
        return UIColor(hue: hue, saturation: min(saturation * dimming, 0.9), brightness: min(brightness, ceiling),
                       alpha: 1)
    }
}
