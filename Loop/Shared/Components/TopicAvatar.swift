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
                        Image(systemName: topic.symbol)
                            .font(.system(size: size * 3 / 7, weight: .semibold))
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
