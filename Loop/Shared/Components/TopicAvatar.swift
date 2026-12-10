import SwiftUI

/// A topic account's avatar: the avatar squircle in the topic's own color with its symbol, or a person account's
/// initials, in its ink, alike in light and dark mode. Lit at the edge like a profile's avatar, so a deep color still
/// reads on black. Initials rather than a person's photo, since the account is Loop's, not theirs.
struct TopicAvatar: View {
    let topic: LoopTopic
    let size: CGFloat

    var body: some View {
        let colors = colors
        AvatarShape()
            .fill(colors.tile)
            .frame(width: size, height: size)
            .overlay {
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
            .overlay {
                ProfileAvatarRim(side: size)
            }
            .accessibilityElement()
            .accessibilityLabel("Topic account")
    }

    /// The squircle's fill and the symbol's color: the topic's, or ink if they don't parse
    private var colors: (tile: Color, symbol: Color) {
        guard let color = Color(hex: topic.color), let ink = Color(hex: topic.ink) else {
            return (.primary, Color(.systemBackground))
        }
        return (color, ink)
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
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

#Preview {
    HStack(spacing: 20) {
        TopicAvatar(topic: LoopTopic(id: "steelers", symbol: "football.fill", color: "#101820", ink: "#FFB612", style: "team"), size: 56)
        TopicAvatar(topic: LoopTopic(id: "nfl", symbol: "trophy.fill", color: "#013369", ink: "#FFFFFF", style: "team"), size: 56)
        TopicAvatar(topic: LoopTopic(id: "politics", symbol: "building.columns.fill", color: "#283F85", ink: "#FFFFFF", layout: "article"), size: 56)
    }
    .padding()
}
