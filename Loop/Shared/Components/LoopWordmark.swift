import SwiftUI

/// The Loop wordmark: "loop" set in Geist at weight 650 and outlined, so it draws the same at every size.
/// The artwork is a template vector in the asset catalog cropped to the ink, so it follows the foreground style.
struct LoopWordmark: View {
    /// Height of the l's ascender in points; 17 matches the toolbar size on the brand proof.
    var ascender: CGFloat = 17
    /// Each change sweeps a soft glass lens across the wordmark once (`GlassBubble.metal`), from before the l to past
    /// the p. Home changes it when a pull to refresh starts. The lens is drawn over
    /// the system background, which is what sits behind Home's toolbar.
    var glassSweeps = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The animator's closures are Sendable, so they get plain values rather than the view's properties
        let height = ascender * Self.heightPerAscender
        let reach = lensReach
        let travels = !reduceMotion

        Self.mark(height: height)
            .keyframeAnimator(initialValue: 0.0, trigger: glassSweeps) { wordmark, progress in
                // The lens draws over the wordmark, only while it passes and only where it is. The wordmark itself
                // never goes through the effect: an offscreen layer smooths its curves slightly differently
                wordmark.overlay {
                    if progress > 0 && progress < 1 {
                        Self.mark(height: height)
                            // Room for letters the lens pushes past the edges, taken back so the copy lines up
                            .padding(reach)
                            .visualEffect { content, proxy in
                                let ink = CGRect(origin: .zero, size: proxy.size).insetBy(dx: reach, dy: reach)
                                let lens = Self.lens(at: progress, over: ink, travels: travels)
                                return content.layerEffect(
                                    Self.glass(center: lens.center, radii: lens.radii),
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
                try? await Self.glass(center: .zero, radii: .zero).compile(as: .layerEffect)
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

    // MARK: - Glass Lens

    /// The lens `progress` of the way through its pass over the wordmark's ink, `ink` in points: its middle, and half
    /// its width and height.
    ///
    /// An upright oval, a superellipse between an ellipse and a squircle, 1.1 times as wide as the wordmark is tall and
    /// 1.5 times as tall, so the letters' tops and feet sit in its soft edge while their middles swell. Picked from
    /// recordings beside a squircle as wide as the word is tall (too faint) and a wider one bending 1.75 times (it
    /// made lumps of the o's). It sweeps straight across, from one half width before the l to one past the p, so it
    /// comes in and goes out with nothing to bend at its edges. With Reduce Motion it doesn't travel: it swells over
    /// the o's and shrinks away in place.
    nonisolated static func lens(at progress: Double, over ink: CGRect, travels: Bool) -> (center: CGPoint, radii: CGSize) {
        let radii = CGSize(width: ink.height * Self.widthShare / 2, height: ink.height * Self.heightShare / 2)
        guard travels else {
            let size = swell(min(progress / swellShare, 1)) * swell(min((1 - progress) / swellShare, 1))
            return (CGPoint(x: ink.midX, y: ink.midY), CGSize(width: radii.width * size, height: radii.height * size))
        }
        let x = ink.minX - radii.width + (ink.width + 2 * radii.width) * progress
        return (CGPoint(x: x, y: ink.midY), radii)
    }

    /// The lens's width and height over the wordmark's height
    private nonisolated static let widthShare: CGFloat = 1.1
    private nonisolated static let heightShare: CGFloat = 1.5
    /// Its superellipse's exponent: 2 is an ellipse, 4 a squircle
    private nonisolated static let exponent: CGFloat = 2.5
    /// How many times the middle magnifies
    private nonisolated static let magnification: CGFloat = 1.6

    /// With Reduce Motion, how much of the pass the lens takes to swell to its size, and again to shrink away
    private nonisolated static let swellShare = 0.18

    /// Eases 0 to 1 with no jump in speed at either end
    private nonisolated static func swell(_ t: Double) -> Double {
        t * t * (3 - 2 * t)
    }

    /// The lens at `center` with `radii`, drawn over the system background
    private nonisolated static func glass(center: CGPoint, radii: CGSize) -> Shader {
        ShaderLibrary.glassBubble(
            .float2(center),
            .float2(radii),
            .float(exponent),
            .float(strength),
            .float(dispersion),
            .color(Color(.systemBackground))
        )
    }

    /// The middle magnifies 1 / (1 - 4 strength) times
    private nonisolated static var strength: CGFloat { (1 - 1 / magnification) / 4 }

    /// The farthest the lens moves any color: its slope peaks at 1.54 (4 d (1 - d²) at d = 0.577) times the
    /// strength, along its taller radius, and blue bends further by the dispersion. Rounded up to whole points so the
    /// padded layer stays on the pixel grid.
    private var lensReach: CGFloat {
        let height = ascender * Self.heightPerAscender
        return (height * Self.heightShare / 2 * Self.strength * 1.54 * (1 + Self.dispersion)).rounded(.up)
    }

    /// Real glass parts red from blue by about 2 percent of the shift, which no one could see at this size. A
    /// quarter makes the edge of each bent stroke visibly colored, and still an edge rather than a doubled letter.
    private nonisolated static let dispersion: CGFloat = 0.25

    /// One pass in a second, as the rod before it took
    private static let sweepDuration: TimeInterval = 1.0

    /// Eased at both ends, where the lens is off the letters, so it is already moving when it reaches the l and still
    /// moving when it leaves the p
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
