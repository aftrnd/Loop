import CoreText
import SwiftUI

/// A topic account's avatar: the avatar squircle in the topic's own color with its symbol, a team's mark, or a person
/// account's initials, in its ink, alike in light and dark mode. Lit at the edge like a profile's avatar, so a deep
/// color still reads on black. Initials rather than a person's photo, since the account is Loop's, not theirs. Drawn
/// with the topic's current look from the directory, whatever look the post carries.
struct TopicAvatar: View {
    let size: CGFloat
    private let given: LoopTopic

    init(topic: LoopTopic, size: CGFloat) {
        self.given = topic
        self.size = size
    }

    private var topic: LoopTopic {
        TopicDirectory.shared.current(given)
    }

    var body: some View {
        let topic = topic
        let colors = palette(of: topic)
        AvatarShape()
            .fill(colors.tile)
            .frame(width: size, height: size)
            .overlay {
                if let monogram = topic.monogram, topic.isTeam {
                    TeamMark(letters: monogram, symbol: topic.symbol, color: colors.symbol, side: size)
                } else {
                    Group {
                        if let monogram = topic.monogram {
                            Text(monogram)
                                .font(.system(size: size * 2 / 5, weight: .semibold))
                        } else {
                            OpticallyCenteredSymbol(name: topic.symbol, pointSize: size * 3 / 7, weight: .semibold)
                        }
                    }
                    .foregroundStyle(colors.symbol)
                }
            }
            .overlay {
                ProfileAvatarRim(side: size)
            }
            .accessibilityElement()
            .accessibilityLabel("Topic account")
    }

    /// The squircle's fill and the symbol's color: the topic's, or ink if they don't parse
    private func palette(of topic: LoopTopic) -> (tile: Color, symbol: Color) {
        guard let color = Color(hex: topic.color), let ink = Color(hex: topic.ink) else {
            return (.primary, Color(.systemBackground))
        }
        return (color, ink)
    }
}

/// A team's mark, in the team's second color: its abbreviation in SF Rounded capitals at their heaviest weight, tracked
/// in so they hold together, over a symbol for its name or its city at half strength, never its logo. The letters cast
/// a shadow on the symbol, so they read as a layer above it.
struct TeamMark: View {
    let letters: String
    let symbol: String
    let color: Color
    let side: CGFloat

    /// Every team's symbol covers a box of the same area, a square this share of the side, whatever its shape, so a
    /// wide mountain and a tall note look as large as each other, each scaled whole. Drawn at one point size they ran
    /// from 0.5 to 0.84 of the side by that measure (median 0.72), the wide ones past the squircle. At 0.56 the cats
    /// hide behind the letters (rendered 2026-12-09).
    private static let symbolSpan: CGFloat = 0.6

    var body: some View {
        ZStack {
            OpticallyCenteredSymbol(name: symbol, pointSize: symbolPointSize, weight: .bold)
                .foregroundStyle(color.opacity(0.5))

            TeamLettering.path(letters, side: side)
                .fill(color)
                // It falls as far as it spreads
                .shadow(color: .black.opacity(0.45), radius: side / 24, y: side / 24)
        }
        .frame(width: side, height: side)
        .clipShape(AvatarShape())
    }

    /// The point size that gives the symbol's ink that area. Ink grows in step with the point size, so one measure, at
    /// the side's size, finds it.
    private var symbolPointSize: CGFloat {
        guard let ink = SymbolInk.measure(symbol, pointSize: side, weight: .bold),
              ink.box.width > 0, ink.box.height > 0 else { return side * Self.symbolSpan }
        return side * side * Self.symbolSpan / (ink.box.width * ink.box.height).squareRoot()
    }
}

/// A team's letters as a path, laid out once per abbreviation and size and kept for the session.
@MainActor
enum TeamLettering {
    /// The type's size against the avatar's side, at which the widest abbreviation, WAS, spans three quarters of it,
    /// so every team's letters stand as tall as every other's
    private static let sizeRatio: CGFloat = 0.34
    /// How far the letters are drawn in toward each other, against the type's size
    private static let trackingRatio: CGFloat = -0.04
    private static var cache: [String: Path] = [:]

    /// The letters centered in a square of the avatar's side. Across by eye, as a symbol is: halfway between the middle
    /// of their ink and of their mass, so the stem of CHI's I doesn't pull it right. Down by their capitals' box, so
    /// every team's stand on one line.
    static func path(_ letters: String, side: CGFloat) -> Path {
        let key = "\(letters) \(side)"
        if let path = cache[key] {
            return path
        }
        let size = side * sizeRatio
        let black = UIFont.systemFont(ofSize: size, weight: .black)
        let font = UIFont(descriptor: black.fontDescriptor.withDesign(.rounded) ?? black.fontDescriptor, size: size)
        let outline = outline(of: letters, font: font as CTFont, tracking: size * trackingRatio)
        let ink = outline.boundingBoxOfPath
        let middle = ((massX(of: outline, in: ink) ?? ink.midX) + ink.midX) / 2
        // Core Text draws upward: flip it, with the letters' middle on the square's
        let placement = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: side / 2 - middle, ty: side / 2 + ink.midY)
        let path = Path(outline).applying(placement)
        cache[key] = path
        return path
    }

    /// The middle of a path's ink across, found by drawing it at 4x and weighing its coverage column by column. A few
    /// thousand pixels, once per abbreviation and size.
    private static func massX(of path: CGPath, in box: CGRect) -> CGFloat? {
        let scale: CGFloat = 4
        let width = Int((box.width * scale).rounded(.up))
        let height = Int((box.height * scale).rounded(.up))
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
              ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.addPath(path)
        context.setFillColor(gray: 1, alpha: 1)
        context.fillPath()

        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height)
        var area = 0.0, moment = 0.0
        for y in 0..<height {
            for x in 0..<width {
                let coverage = Double(pixels[y * width + x])
                area += coverage
                moment += coverage * (Double(x) + 0.5)
            }
        }
        guard area > 0 else { return nil }
        return box.minX + CGFloat(moment / area) / scale
    }

    /// The text's glyphs as one path, on a baseline at zero
    private static func outline(of text: String, font: CTFont, tracking: CGFloat) -> CGPath {
        let string = NSAttributedString(string: text, attributes: [.font: font, .kern: tracking])
        let line = CTLineCreateWithAttributedString(string)
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                if let glyphPath = CTFontCreatePathForGlyph(font, glyph, nil) {
                    path.addPath(glyphPath, transform: CGAffineTransform(translationX: position.x, y: position.y))
                }
            }
        }
        return path
    }
}

/// An SF Symbol centered by eye: halfway between the middle of its ink and the middle of its mass. Centered by its
/// edges, a drawing whose weight sits to one side still looks off center: apple.logo's leaf is light and its body
/// heavy, so it looked low. All the way to its mass overcorrects (the apple then floats), and a round symbol has its
/// mass at its middle, so it doesn't move.
struct OpticallyCenteredSymbol: View {
    let name: String
    let pointSize: CGFloat
    let weight: UIImage.SymbolWeight

    var body: some View {
        if let ink = SymbolInk.measure(name, pointSize: pointSize, weight: weight) {
            Image(uiImage: ink.image)
                .renderingMode(.template)
                .offset(x: ink.frame.midX - ink.center.x, y: ink.frame.midY - ink.center.y)
        } else {
            Image(systemName: name)
                .font(.system(size: pointSize, weight: Font.Weight(weight)))
        }
    }
}

/// Where an SF Symbol's ink sits inside its image, found once per symbol, size and weight by drawing it at 3x and
/// reading its coverage, then kept for the session. A drawing a few dozen pixels on a side: about a third of a
/// millisecond each on the simulator (2026-12-09). Its mass is its silhouette's: each row filled from its first ink to its last, so the
/// seams of a ball or the hole of a ring don't pull a round symbol off its middle.
@MainActor
enum SymbolInk {
    struct Measure {
        let image: UIImage
        /// The image's bounds, in points
        let frame: CGRect
        /// The smallest rectangle around its ink, in points
        let box: CGRect
        /// The middle of its silhouette's area, in points
        let mass: CGPoint

        /// Where it looks centered: halfway from the middle of its box to its mass
        var center: CGPoint {
            CGPoint(x: (box.midX + mass.x) / 2, y: (box.midY + mass.y) / 2)
        }
    }

    private static var cache: [String: Measure] = [:]
    private static let scale: CGFloat = 3

    static func measure(_ name: String, pointSize: CGFloat, weight: UIImage.SymbolWeight) -> Measure? {
        let key = "\(name) \(pointSize) \(weight.rawValue)"
        if let measure = cache[key] {
            return measure
        }
        let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        guard let image = UIImage(systemName: name, withConfiguration: configuration),
              let ink = ink(of: image) else { return nil }
        let measure = Measure(image: image, frame: CGRect(origin: .zero, size: image.size), box: ink.box, mass: ink.mass)
        cache[key] = measure
        return measure
    }

    private static func ink(of image: UIImage) -> (box: CGRect, mass: CGPoint)? {
        let width = Int((image.size.width * scale).rounded(.up))
        let height = Int((image.size.height * scale).rounded(.up))
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        // UIKit's coordinates, top left, so the first row in memory is the image's top
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        UIGraphicsPushContext(context)
        image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: CGRect(origin: .zero, size: image.size))
        UIGraphicsPopContext()

        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var minX = width, minY = height, maxX = -1, maxY = -1
        var area = 0.0, momentX = 0.0, momentY = 0.0
        for y in 0..<height {
            var first = -1, last = -1
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 0 {
                if first < 0 { first = x }
                last = x
            }
            guard first >= 0 else { continue }
            minX = min(minX, first)
            maxX = max(maxX, last)
            minY = min(minY, y)
            maxY = y
            let span = Double(last - first + 1)
            area += span
            momentX += span * (Double(first + last + 1) / 2)
            momentY += span * (Double(y) + 0.5)
        }
        guard area > 0 else { return nil }
        let box = CGRect(
            x: CGFloat(minX) / scale,
            y: CGFloat(minY) / scale,
            width: CGFloat(maxX - minX + 1) / scale,
            height: CGFloat(maxY - minY + 1) / scale
        )
        let mass = CGPoint(x: momentX / area / scale, y: momentY / area / scale)
        return (box, mass)
    }
}

private extension Font.Weight {
    init(_ weight: UIImage.SymbolWeight) {
        self = switch weight {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        default: .regular
        }
    }
}

extension Color {
    /// A color from `#RRGGBB`, or nil if the string isn't one
    init?(hex: String) {
        guard let components = SRGBComponents(hex: hex) else { return nil }
        self.init(components)
    }

    init(_ components: SRGBComponents) {
        self.init(red: components.red, green: components.green, blue: components.blue)
    }
}

/// A color's sRGB components, for measuring how type reads on it.
struct SRGBComponents: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    /// From `#RRGGBB`, or nil if the string isn't one
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Its relative luminance, as WCAG defines it
    var luminance: Double {
        func linear(_ component: Double) -> Double {
            component <= 0.03928 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// How white type reads on it, from 1 to 21; WCAG asks 4.5 of small type and 3 of large
    var contrastWithWhite: Double {
        1.05 / (luminance + 0.05)
    }

    /// Itself, its components scaled toward black, from 1 (unchanged) to 0 (black)
    func scaled(by factor: Double) -> SRGBComponents {
        SRGBComponents(red: red * factor, green: green * factor, blue: blue * factor)
    }
}

#Preview {
    HStack(spacing: 20) {
        TopicAvatar(topic: LoopTopic(id: "steelers", symbol: "hammer.fill", color: "#101820", ink: "#FFB612", style: "team", monogram: "PIT"), size: 56)
        TopicAvatar(topic: LoopTopic(id: "nfl", symbol: "trophy.fill", color: "#013369", ink: "#FFFFFF", style: "team"), size: 56)
        TopicAvatar(topic: LoopTopic(id: "politics", symbol: "building.columns.fill", color: "#283F85", ink: "#FFFFFF", layout: "article"), size: 56)
    }
    .padding()
}
