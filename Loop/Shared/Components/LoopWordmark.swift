import SwiftUI

/// The Loop wordmark: "loop" set in Geist at weight 650 and outlined, so it draws the same at every size.
/// The artwork is a template vector in the asset catalog cropped to the ink, so it follows the foreground style.
struct LoopWordmark: View {
    /// Height of the l's ascender in points; 17 matches the toolbar size on the brand proof.
    var ascender: CGFloat = 17
    /// Each change sends a glass bubble through the wordmark once (`GlassBubble.metal`): it forms on the l, loops
    /// once over the o's and is gone on the p. Home changes it when a pull to refresh starts. The bubble is drawn over
    /// the system background, which is what sits behind Home's toolbar.
    var glassSweeps = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The animator's closures are Sendable, so they get plain values rather than the view's properties
        let height = ascender * Self.heightPerAscender
        let reach = bubbleReach
        let travels = !reduceMotion

        Self.mark(height: height)
            .keyframeAnimator(initialValue: 0.0, trigger: glassSweeps) { wordmark, progress in
                // The bubble draws over the wordmark, only while it passes and only where it is. The wordmark itself
                // never goes through the effect: an offscreen layer smooths its curves slightly differently
                wordmark.overlay {
                    if progress > 0 && progress < 1 {
                        Self.mark(height: height)
                            // Room for letters the bubble pushes past the edges, taken back so the copy lines up
                            .padding(reach)
                            .visualEffect { content, proxy in
                                let ink = CGRect(origin: .zero, size: proxy.size).insetBy(dx: reach, dy: reach)
                                let bubble = Self.bubble(at: progress, over: ink, travels: travels)
                                return content.layerEffect(
                                    Self.glass(center: bubble.center, radius: bubble.radius),
                                    maxSampleOffset: CGSize(width: reach, height: reach)
                                )
                            }
                            .padding(-reach)
                            .accessibilityHidden(true)
                    }
                }
            } keyframes: { _ in
                LinearKeyframe(1.0, duration: Self.sweepDuration, timingCurve: Self.sweepCurve)
            }
            .task {
                // SwiftUI otherwise compiles the shader on its first use, and on a fresh install that stall cost the
                // first pass about half its frames. Once per launch. If this fails, it still compiles on first use
                guard !Self.glassCompileStarted else { return }
                Self.glassCompileStarted = true
                try? await Self.glass(center: .zero, radius: 0).compile(as: .layerEffect)
            }
            .accessibilityLabel(AppInfo.name)
            .accessibilityAddTraits(.isHeader)
    }

    private nonisolated static func mark(height: CGFloat) -> some View {
        Image("LoopWordmark")
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .foregroundStyle(.primary)
    }

    /// Ink height (ascender 710 plus descender 150, in font units) over the ascender.
    private static let heightPerAscender: CGFloat = 860 / 710

    // MARK: - Glass Bubble

    /// Places in the wordmark's drawing, in font units from its ink's top left corner (the artwork's view box)
    private enum Units {
        static let height: CGFloat = 860
        /// The middle of the l's stem, where the bubble forms
        static let lStem: CGFloat = 69.5
        /// The middle of the p's bowl, where it is gone
        static let pBowl: CGFloat = 1620.5
        /// The middle of the o's height, the line the bubble travels on
        static let oMiddle: CGFloat = 442.5
        /// An o's width and height
        static let oWidth: CGFloat = 534.5
        static let oHeight: CGFloat = 559
    }

    /// The bubble `progress` of the way through its pass over the wordmark's ink, `ink` in points.
    ///
    /// Its radius is an o's width, so its middle holds a whole o (magnified 1.5 times, to 19 points at the toolbar
    /// size) with the next letter bending in its rim. It travels from the l's stem to the p's bowl along the loop
    /// curve the caught-up line ties, x = a u + r sin u, one turn: out to the second o's middle (within 0.33 points),
    /// back over the first and on to the p, fastest along the bottom and slowest at the top, like anything that
    /// loops. The loop rises a quarter of an o's height: risen half of it or to the top of the l, the bubble had the
    /// o's tops in its rim, which squeezed them into smears. It swells from nothing on the l and shrinks to nothing on
    /// the p rather than sliding in from beyond the letters. With Reduce Motion it doesn't travel: it swells over the
    /// o's and shrinks away in place.
    nonisolated static func bubble(at progress: Double, over ink: CGRect, travels: Bool) -> (center: CGPoint, radius: CGFloat) {
        let scale = ink.height / Units.height
        let start = CGPoint(x: ink.minX + Units.lStem * scale, y: ink.minY + Units.oMiddle * scale)
        let travel = (Units.pBowl - Units.lStem) * scale
        let size = swell(min(progress / swellShare, 1)) * swell(min((1 - progress) / swellShare, 1))
        let radius = Units.oWidth * scale * size
        guard travels else {
            return (CGPoint(x: start.x + travel / 2, y: start.y), radius)
        }
        let turn = 2 * Double.pi * progress
        let advance = travel / (2 * .pi)
        let loop = advance * loopPerAdvance
        let rise = Units.oHeight / 4 * scale
        return (
            CGPoint(x: start.x + advance * turn + loop * sin(turn), y: start.y - rise * (1 - cos(turn)) / 2),
            radius
        )
    }

    /// The loop's radius over its advance: the size that carries the bubble out to the second o's middle
    private nonisolated static let loopPerAdvance: CGFloat = 2.2

    /// How much of the pass the bubble takes to swell to its size, and again to shrink away
    private nonisolated static let swellShare = 0.18

    /// Eases 0 to 1 with no jump in speed at either end
    private nonisolated static func swell(_ t: Double) -> Double {
        t * t * (3 - 2 * t)
    }

    /// The bubble at `center` with `radius`, drawn over the system background
    private nonisolated static func glass(center: CGPoint, radius: CGFloat) -> Shader {
        ShaderLibrary.glassBubble(
            .float2(center),
            .float(radius),
            .float(dispersion),
            .color(Color(.systemBackground))
        )
    }

    /// The farthest the bubble moves any color: glass's shift peaks at 0.2313 of its radius, and blue bends further
    /// by the dispersion. Rounded up to whole points so the padded layer stays on the pixel grid; 4 at the toolbar
    /// size (3.70 before rounding).
    private var bubbleReach: CGFloat {
        let radius = Units.oWidth / Units.height * ascender * Self.heightPerAscender
        return (radius * 0.2313 * (1 + Self.dispersion)).rounded(.up)
    }

    /// Real glass parts red from blue by about 2 percent of the shift, which no one could see at this size. A
    /// quarter puts them about 1.5 points apart where the bubble bends most: wide enough for an eye at arm's length
    /// to see the edge as colored (color vision resolves several times coarser than light and dark), and still an
    /// edge rather than a doubled letter.
    private nonisolated static let dispersion: CGFloat = 0.25

    /// One pass in 1.2 seconds, so the swing back over the o's has time to read
    private static let sweepDuration: TimeInterval = 1.2

    /// Eased at both ends, where the bubble is small, so it moves fastest while it is whole
    private static let sweepCurve = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.2, y: 0),
        endControlPoint: UnitPoint(x: 0.8, y: 1)
    )

    /// Set once the background compile has started, so it runs once per launch however often the wordmark appears.
    private static var glassCompileStarted = false
}

// MARK: - Preview

#Preview {
    @Previewable @State var sweeps = 0

    VStack(spacing: 32) {
        LoopWordmark(ascender: 64, glassSweeps: sweeps)
        LoopWordmark(glassSweeps: sweeps)
        Button("Sweep") { sweeps += 1 }
    }
    .padding()
}
