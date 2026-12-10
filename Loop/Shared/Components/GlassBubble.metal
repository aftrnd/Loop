#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// MARK: - Shader

/// A soft glass lens over a layer of single-color ink on a plain background: a squircle seen from above, thickest
/// in the middle and thinning to nothing at its edge with no ridge, so it magnifies what is under its middle and
/// hands the image back to the page gradually instead of at a seam. It draws only the area the lens covers, opaque,
/// and nothing elsewhere, so it goes over the ink it bends.
///
/// The lens shows only through what it does to the ink, so it reads the same in light and dark. It draws no
/// highlight: light added on top shows only where the layer is dark, which is the letters in light mode but the
/// empty background in dark mode.
///
/// - `center`: the lens's middle, in the layer's points.
/// - `radii`: half its width and half its height, in points.
/// - `exponent`: the squircle's: 2 is an ellipse, higher is squarer.
/// - `strength`: how much it bends; the middle magnifies 1 / (1 - 4 strength) times.
/// - `dispersion`: how much further blue bends than green, and red less, as a share of the shift.
/// - `background`: the color under the layer.
[[ stitchable ]] half4 glassBubble(float2 position, SwiftUI::Layer layer, float2 center, float2 radii, float exponent, float strength, float dispersion, half4 background) {
    float2 q = (position - center) / radii;
    float2 aq = abs(q);
    // The squircle's own distance from the middle: 0 there, 1 on the edge
    float d = pow(pow(aq.x, exponent) + pow(aq.y, exponent), 1 / exponent);
    if (d >= 1) {
        return half4(0);
    }

    // Thickness (1 - d²)², flat at the edge. Light bends by the surface's slope, 4 d (1 - d²), outward along the
    // squircle's gradient, so each point shows what lies nearer the middle: magnified there, gently compressed
    // toward the edge, untouched at it
    float2 gradient = d > 0 ? sign(q) * pow(aq, exponent - 1) / pow(d, exponent - 1) : float2(0);
    float2 shift = radii * gradient * strength * 4 * d * (1 - d * d);
    half4 red = layer.sample(position - shift * (1 - dispersion));
    half4 green = layer.sample(position - shift);
    half4 blue = layer.sample(position - shift * (1 + dispersion));

    // Each channel sees the ink at its own place, so each mixes ink and background by its own coverage: where only
    // red still covers ink, black ink on white shows cyan and white ink on black shows red
    half3 coverage = half3(red.a, green.a, blue.a);
    half total = red.a + green.a + blue.a;
    half3 ink = total > 0 ? (red.rgb + green.rgb + blue.rgb) / total : half3(0);
    return half4(mix(background.rgb, ink, coverage), 1);
}
