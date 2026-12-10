import SwiftUI
import UIKit

// MARK: - Particle

/// One small heart in a like burst. It grows out of the like button's heart and is thrown out; light as it is, the air
/// slows it at once, so the burst opens wide in a tenth of a second and the hearts then drift down. Some fade out in the
/// air. The rest come down onto the shelf below (the divider under the post): over it, a heart lands upright, squashes
/// against it, hops once, squashes again lighter, and fades shrinking into the line as soon as it is still; past the
/// shelf's end it falls by and fades on the way down. Its motion is a closed-form function of time, so nothing is
/// stored per frame.
struct HeartParticle {
    /// Its direction as it leaves the heart, from straight up, positive to the right
    let launchAngle: Angle
    /// Its speed as it leaves, in points per second
    let launchSpeed: CGFloat
    /// Its tilt as it leaves the heart. It turns at a steady rate and comes down upright
    let launchTilt: Angle
    /// For a heart that fades out in the air, the share of its flight it is gone by; nil for one that comes down
    let airShare: Double?

    /// Points per second squared, and the air's drag per second: a heart falls at most `gravity / drag`, 240 points a
    /// second, and comes down onto the divider about a third of a second after it leaves
    static let gravity: CGFloat = 2400
    static let drag: CGFloat = 10
    /// The share of its landing speed a heart keeps for its one hop
    static let restitution: CGFloat = 0.45
    /// How long a heart presses into the line each time it lands, and how much shorter it gets at the deepest point
    /// of the first landing. The second, slower landing squashes it by the restitution's share of that
    static let contact: Double = 0.05
    static let squashDepth: CGFloat = 0.22
    /// How long a landed heart sits still on the line before it fades: just long enough to see it there. And how long
    /// any heart takes to fade, shrinking to `fadedScale` of its size (into the line, for one that landed)
    static let hold: Double = 0.08
    static let fadeDuration: Double = 0.16
    static let fadedScale: CGFloat = 0.5
    /// How long a heart takes to come out of the like button's heart, and the share of its size it starts at
    static let emergeDuration: Double = 0.06
    static let emergeScale: CGFloat = 0.3

    struct Pose {
        var position: CGPoint
        var tilt: Angle
        var opacity: Double
        /// Its height over its resting height, about the bottom of its ink; its width grows by the square root of the
        /// inverse, so a squashed heart spreads along the line
        var squash: CGFloat = 1
        /// Its size, about the bottom of its ink
        var scale: CGFloat = 1
    }

    // MARK: Motion

    private var launch: CGVector {
        let angle = CGFloat(launchAngle.radians)
        return CGVector(dx: launchSpeed * sin(angle), dy: -launchSpeed * cos(angle))
    }

    /// How far it has gone from the heart's center `t` seconds after leaving it, y down: under gravity, slowed by drag
    private func travel(at t: CGFloat) -> CGVector {
        let k = Self.drag
        let terminal = Self.gravity / k
        let spent = (1 - exp(-k * t)) / k
        return CGVector(dx: launch.dx * spent, dy: terminal * t + (launch.dy - terminal) * spent)
    }

    /// How fast it is falling `t` seconds after leaving
    private func fallSpeed(at t: CGFloat) -> CGFloat {
        let terminal = Self.gravity / Self.drag
        return terminal + (launch.dy - terminal) * exp(-Self.drag * t)
    }

    /// When it is highest
    private var apexTime: CGFloat {
        let terminal = Self.gravity / Self.drag
        return launch.dy < 0 ? log((terminal - launch.dy) / terminal) / Self.drag : 0
    }

    /// When it is `depth` below the heart's center on its way down. Past its apex it only falls, so halving finds it
    private func time(toFall depth: CGFloat) -> CGFloat {
        var low = apexTime
        var high = low + 2
        for _ in 0..<32 {
            let middle = (low + high) / 2
            if travel(at: middle).dy < depth { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }

    /// Its flight from a heart at `origin`: when it comes down to the shelf's height (its ink's bottom on the shelf's
    /// top edge), or with no shelf back to the heart's height, where, and whether it lands there
    private struct Arc {
        let landing: CGFloat
        let landingX: CGFloat
        /// How far below the heart's center its own center is when it comes down
        let rest: CGFloat
        let lands: Bool
    }

    /// A heart rests on the shelf if any of it is over it: its center up to its half width past either end
    private func arc(from origin: CGPoint, shelf: CGRect?, inkBelowCenter: CGFloat, halfWidth: CGFloat) -> Arc {
        let rest = shelf.map { $0.minY - inkBelowCenter - origin.y } ?? 0
        let landing = time(toFall: rest)
        let landingX = origin.x + travel(at: landing).dx
        return Arc(
            landing: landing,
            landingX: landingX,
            rest: rest,
            lands: airShare == nil && shelf.map { ($0.minX - halfWidth)...($0.maxX + halfWidth) ~= landingX } == true
        )
    }

    // MARK: Pose

    /// When it lands on the shelf, in seconds into the burst; nil if it never does
    func landingTime(from origin: CGPoint, shelf: CGRect?, inkBelowCenter: CGFloat, halfWidth: CGFloat) -> Double? {
        let arc = arc(from: origin, shelf: shelf, inkBelowCenter: inkBelowCenter, halfWidth: halfWidth)
        return arc.lands ? Double(arc.landing) : nil
    }

    /// Its pose `time` seconds into a burst from `origin`. `inkBelowCenter` is how far the heart's ink reaches below
    /// its center, and `halfWidth` how far it reaches to the side. With no shelf at all it fades out on the way down,
    /// gone by the time it is back at the heart's height.
    func pose(at time: Double, from origin: CGPoint, shelf: CGRect?, inkBelowCenter: CGFloat, halfWidth: CGFloat) -> Pose {
        let t = CGFloat(time)
        let arc = arc(from: origin, shelf: shelf, inkBelowCenter: inkBelowCenter, halfWidth: halfWidth)
        let landing = arc.landing

        guard arc.lands, t >= landing else {
            let travel = travel(at: t)
            let emerged = min(1, time / Self.emergeDuration)
            var pose = Pose(
                position: CGPoint(x: origin.x + travel.dx, y: origin.y + travel.dy),
                tilt: launchTilt * Double(max(0, 1 - t / landing)),
                opacity: 1,
                scale: Self.emergeScale + (1 - Self.emergeScale) * CGFloat(1 - (1 - emerged) * (1 - emerged))
            )
            // When it is gone, if it doesn't land: in the air, past the shelf's end a moment after it falls by, or with
            // no shelf back at the heart's height
            let fading: Double
            if let airShare {
                fading = (time - Double(landing) * airShare + Self.fadeDuration) / Self.fadeDuration
            } else if shelf == nil {
                fading = Double((t - apexTime) / (landing - apexTime))
            } else {
                fading = (time - Double(landing)) / Self.fadeDuration
            }
            let faded = min(1, max(0, fading))
            pose.opacity = 1 - faded
            pose.scale *= 1 - (1 - Self.fadedScale) * CGFloat(faded * faded)
            return pose
        }

        // Pressed into the line, one hop straight up, pressed in again lighter, then still
        let g = Self.gravity
        let contact = CGFloat(Self.contact)
        let hopSpeed = Self.restitution * fallSpeed(at: landing)
        let hopDuration = 2 * hopSpeed / g
        let since = t - landing
        var lift: CGFloat = 0
        var squash: CGFloat = 1
        if since < contact {
            squash = 1 - Self.squashDepth * sin(.pi * since / contact)
        } else if since < contact + hopDuration {
            let hop = since - contact
            lift = hopSpeed * hop - g * hop * hop / 2
        } else if since < 2 * contact + hopDuration {
            squash = 1 - Self.squashDepth * Self.restitution * sin(.pi * (since - contact - hopDuration) / contact)
        }

        // Then it fades on its own clock, so the hearts go in the order they landed
        let still = Double(landing + 2 * contact + hopDuration)
        let fading = min(1, max(0, (time - still - Self.hold) / Self.fadeDuration))
        return Pose(
            position: CGPoint(x: arc.landingX, y: origin.y + arc.rest - lift),
            tilt: .zero,
            opacity: 1 - fading,
            squash: squash,
            scale: 1 - (1 - Self.fadedScale) * CGFloat(fading * fading)
        )
    }
}

// MARK: - Burst

/// The hearts one tap on a like button sends out, and when
struct LikeBurst: Identifiable {
    let id = UUID()
    let startDate: Date
    let particles: [HeartParticle]

    /// Long enough for the last heart to land, hop, sit and fade wherever a post's divider sits below its heart (about
    /// 0.8 seconds with it 25pt below in the feed), so no heart is cut off
    static let duration: Double = 1.0
    /// The ring that opens out of the heart as it fills: how long it takes, and its radius from first to last, from
    /// the heart's half width (9pt) to just past its pop
    static let ringDuration: Double = 0.24
    static let ringRadii: ClosedRange<CGFloat> = 9...17
    static let ringWidth: CGFloat = 2

    /// Seven hearts alike in size, thrown out evenly to both sides. Two, 16 degrees either side of straight up, fall
    /// past the heart's sides and land on the line under it, mirrored, 11pt either side of its center (in the feed the
    /// divider starts 9pt left of it, so that is as wide as both can land). The other five are spray: one straight up,
    /// gone at the top of its rise, and four wide, at 36 and 58 degrees, gone on the way down. Each leans the way it
    /// flies, and a little jitter keeps any two bursts from matching. At 400 points a second the highest rises 16.5pt,
    /// its ink 20.7pt above the heart's center, clear of the descenders of the post's last line, 22pt above it.
    static func make(at startDate: Date = .now) -> LikeBurst {
        let lanes: [(angle: Double, gone: ClosedRange<Double>?)] = [
            (-58, 0.55...0.75), (-36, 0.6...0.8), (-16, nil), (0, 0.3...0.4), (16, nil), (36, 0.6...0.8), (58, 0.55...0.75),
        ]
        let particles = lanes.map { lane in
            HeartParticle(
                launchAngle: .degrees(lane.angle + .random(in: -1.5...1.5)),
                launchSpeed: 400 * .random(in: 0.96...1.04),
                launchTilt: .degrees(0.6 * lane.angle + .random(in: -4...4)),
                airShare: lane.gone.map { .random(in: $0) }
            )
        }
        return LikeBurst(startDate: startDate, particles: particles)
    }
}

// MARK: - Haptics

/// What a like feels like: a firm tap as the heart fills, then a faint tick for each small heart as it lands on the line.
/// Unliking is one light tap.
@MainActor
enum LikeHaptics {
    private static let pop = UIImpactFeedbackGenerator(style: .rigid)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let tick = UIImpactFeedbackGenerator(style: .soft)

    static func liked() {
        pop.impactOccurred(intensity: 1)
        tick.prepare()
    }

    static func unliked() {
        light.impactOccurred(intensity: 0.6)
    }

    /// A tick at each of these times, in seconds from now
    static func landings(after delays: [Double]) {
        for delay in delays.sorted() {
            Task {
                try? await Task.sleep(for: .seconds(delay))
                tick.impactOccurred(intensity: 0.5)
            }
        }
    }
}

// MARK: - Layer

/// The like buttons inside a view, with the bursts each is playing, and the shelves their hearts can land on
private struct LikeBurstLayout {
    struct Heart {
        let bounds: Anchor<CGRect>
        let bursts: [LikeBurst]
    }

    var hearts: [Heart] = []
    var shelves: [Anchor<CGRect>] = []
}

private struct LikeBurstLayoutKey: PreferenceKey {
    static let defaultValue = LikeBurstLayout()

    static func reduce(value: inout LikeBurstLayout, nextValue: () -> LikeBurstLayout) {
        let next = nextValue()
        value.hearts += next.hearts
        value.shelves += next.shelves
    }
}

extension View {
    /// Reports this heart and the bursts it is playing to the enclosing `likeBurstLayer()`, which draws them from
    /// the heart's center
    func likeBurstSource(_ bursts: [LikeBurst]) -> some View {
        anchorPreference(key: LikeBurstLayoutKey.self, value: .bounds) {
            LikeBurstLayout(hearts: [LikeBurstLayout.Heart(bounds: $0, bursts: bursts)])
        }
    }

    /// Marks this view's top edge as a shelf the hearts of a like burst land on
    func likeBurstShelf() -> some View {
        anchorPreference(key: LikeBurstLayoutKey.self, value: .bounds) { LikeBurstLayout(shelves: [$0]) }
    }

    /// Draws the like bursts started inside this view over it, so the hearts can leave the post that started them
    /// and land on a shelf inside this view. Put it on a feed row: the post and the divider below it.
    func likeBurstLayer() -> some View {
        overlayPreferenceValue(LikeBurstLayoutKey.self) { layout in
            if layout.hearts.contains(where: { !$0.bursts.isEmpty }) {
                LikeBurstCanvas(layout: layout)
            }
        }
        // The bursts are drawn here, not again by a layer further out
        .transformPreference(LikeBurstLayoutKey.self) { $0 = LikeBurstLayout() }
    }
}

private struct LikeBurstCanvas: View {
    let layout: LikeBurstLayout

    /// The bursts whose landings have been felt
    @State private var felt: Set<UUID> = []

    private struct Flight {
        let origin: CGPoint
        let shelf: CGRect?
        let bursts: [LikeBurst]
    }

    private let heartSymbolID = 0
    /// The small hearts' point size: half the like button's
    private static let heartPointSize = CardLayoutConstants.actionButtonIconSize / 2
    /// SF Symbols carry a margin: heart.fill's ink fills this share of its frame's height, centered in it (16.67 of
    /// 20pt at 18pt, 80.67 of 97pt at 90pt, measured at 3x on the iOS 27 simulator). A landed heart rests its ink,
    /// not its frame, on the shelf.
    private static let heartInkHeight: CGFloat = 0.83
    /// A small heart's symbol frame
    private static let heartSize: CGSize = {
        let configuration = UIImage.SymbolConfiguration(pointSize: heartPointSize)
        return UIImage(systemName: "heart.fill", withConfiguration: configuration)?.size
            ?? CGSize(width: heartPointSize, height: heartPointSize)
    }()
    /// How far a small heart's ink reaches below its center
    private static let inkBelowCenter = heartSize.height * heartInkHeight / 2

    var body: some View {
        GeometryReader { proxy in
            let flights = flights(in: proxy)
            TimelineView(.animation) { timeline in
                Canvas { context, _ in
                    guard let heart = context.resolveSymbol(id: heartSymbolID) else { return }
                    for flight in flights {
                        for burst in flight.bursts {
                            let time = timeline.date.timeIntervalSince(burst.startDate)
                            guard time >= 0, time < LikeBurst.duration else { continue }
                            drawRing(in: context, at: flight.origin, time: time)
                            for particle in burst.particles {
                                let pose = particle.pose(
                                    at: time,
                                    from: flight.origin,
                                    shelf: flight.shelf,
                                    inkBelowCenter: Self.inkBelowCenter,
                                    halfWidth: Self.heartSize.width / 2
                                )
                                var heartContext = context
                                heartContext.opacity = pose.opacity
                                heartContext.translateBy(x: pose.position.x, y: pose.position.y)
                                heartContext.rotate(by: pose.tilt)
                                // Squashed and shrunk about the bottom of its ink, so a landed heart stays on the line
                                heartContext.translateBy(x: 0, y: Self.inkBelowCenter)
                                heartContext.scaleBy(x: pose.scale / pose.squash.squareRoot(), y: pose.scale * pose.squash)
                                heartContext.translateBy(x: 0, y: -Self.inkBelowCenter)
                                heartContext.draw(heart, at: .zero)
                            }
                        }
                    }
                } symbols: {
                    Image(systemName: "heart.fill")
                        .font(.system(size: Self.heartPointSize))
                        .foregroundStyle(.red)
                        .tag(heartSymbolID)
                }
            }
            .onChange(of: layout.hearts.flatMap { $0.bursts.map(\.id) }, initial: true) {
                feelLandings(of: flights)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A thin ring opening out of the heart and thinning to nothing, eased out so it snaps open and slows
    private func drawRing(in context: GraphicsContext, at origin: CGPoint, time: Double) {
        guard time < LikeBurst.ringDuration else { return }
        let progress = time / LikeBurst.ringDuration
        let eased = CGFloat(1 - pow(1 - progress, 3))
        let radius = LikeBurst.ringRadii.lowerBound + (LikeBurst.ringRadii.upperBound - LikeBurst.ringRadii.lowerBound) * eased
        let ring = Path(ellipseIn: CGRect(x: origin.x - radius, y: origin.y - radius, width: 2 * radius, height: 2 * radius))
        context.stroke(ring, with: .color(.red.opacity(1 - progress)), lineWidth: LikeBurst.ringWidth * CGFloat(1 - progress))
    }

    /// Ticks for the hearts of each new burst that land, at the moments they land
    private func feelLandings(of flights: [Flight]) {
        for flight in flights {
            for burst in flight.bursts where !felt.contains(burst.id) {
                felt.insert(burst.id)
                let elapsed = Date.now.timeIntervalSince(burst.startDate)
                let delays = burst.particles.compactMap {
                    $0.landingTime(
                        from: flight.origin,
                        shelf: flight.shelf,
                        inkBelowCenter: Self.inkBelowCenter,
                        halfWidth: Self.heartSize.width / 2
                    )
                }
                LikeHaptics.landings(after: delays.map { $0 - elapsed }.filter { $0 > 0 })
            }
        }
    }

    /// Each playing heart's center, and the shelf its hearts land on: the first one below it, unless another like
    /// button sits between them. Then the post goes on below the heart (a reply, more of the thread), and its hearts
    /// fade out on the way down rather than fall through it.
    private func flights(in proxy: GeometryProxy) -> [Flight] {
        let hearts = layout.hearts.map { (frame: proxy[$0.bounds], bursts: $0.bursts) }
        let shelves = layout.shelves.map { proxy[$0] }
        return hearts.filter { !$0.bursts.isEmpty }.map { heart in
            let origin = CGPoint(x: heart.frame.midX, y: heart.frame.midY)
            let shelf = shelves.filter { $0.minY > origin.y }.min { $0.minY < $1.minY }
            let isCovered = shelf.map { shelf in
                hearts.contains { $0.frame.midY > origin.y && $0.frame.midY < shelf.minY }
            } ?? false
            return Flight(origin: origin, shelf: isCovered ? nil : shelf, bursts: heart.bursts)
        }
    }
}

// MARK: - Preview

#Preview {
    @Previewable @State var likes = 0

    BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing) {
        PostActions(isLiked: likes > 0, likeCount: likes, onLike: { likes += 1 }, commentCount: 2, onComment: {})
        PostDivider()
    }
    .likeBurstLayer()
    .padding()
}
