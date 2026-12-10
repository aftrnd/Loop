#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// MARK: - Refraction

/// How far a dome of glass lying on the page moves what is under it, as a share of its radius, at `u`: the distance
/// from the dome's middle over its radius, 0 to 1. A ray looking straight down enters the curved top, bends toward
/// the surface normal (Snell's law) and crosses the glass's thickness at that angle; the distance it covers toward
/// the middle is the shift. The normal leans along the line from the middle, so the ray stays in that plane and the
/// dome bends exactly as a rod bends across its axis, turned all the way round. The shift is zero in the middle,
/// peaks at 0.231 near u = 0.84 and falls back to zero at the rim, where the glass is thinnest. So the middle
/// magnifies (1.5 times for glass, in both directions) and the rim squeezes the image into a thin ring: the edge you
/// see without the bubble drawing one.
static float domeShift(float u, float index) {
    float thickness = sqrt(1 - u * u);
    float tilt = asin(u);
    float refracted = asin(u / index);
    return thickness * tan(tilt - refracted);
}

// MARK: - Shader

/// A glass bubble over a layer of single-color ink on a plain background. It draws only the disc the bubble covers,
/// opaque, and nothing elsewhere, so it goes over the ink it bends.
///
/// The bubble shows only through what it does to the ink, so it reads the same in light and dark. It draws no
/// highlight: light added on top shows only where the layer is dark, which is the letters in light mode but the
/// empty background in dark mode.
///
/// - `center`: the bubble's middle, in the layer's points.
/// - `radius`: its radius in points; 0 draws nothing.
/// - `dispersion`: how much further blue bends than green, and red less, as a share of the shift.
/// - `background`: the color under the layer.
[[ stitchable ]] half4 glassBubble(float2 position, SwiftUI::Layer layer, float2 center, float radius, float dispersion, half4 background) {
    float2 offset = position - center;
    float distance = length(offset);
    if (distance >= radius) {
        return half4(0);
    }

    // Crown glass bends light with an index of 1.5, toward the middle along the line through it
    float2 toward = distance > 0 ? offset / distance : float2(0);
    float2 shift = toward * radius * domeShift(distance / radius, 1.5);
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
