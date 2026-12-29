#include <metal_stdlib>
using namespace metal;

// A bounded, analytic halo. Every pigment comes from the host's semantic
// palette; motion changes illumination rather than introducing a second theme.
[[ stitchable ]] half4 spiraOnboardingAtmosphere(
    float2 position, half4 color, float2 size, float time, float stage,
    float dark, float settled, float blocked,
    half4 canvas, half4 surface, half4 accent, half4 accentWash,
    half4 successWash, half4 warningWash
) {
    float2 uv = position / max(size, float2(1.0));
    float2 p = (uv - 0.5) * float2(size.x / max(size.y, 1.0), 1.0);
    float t = time * 0.28;
    // Both appearances share the original breathing halo and ribbon geometry.
    // Its center sits at the lower edge, leaving the reading region quiet.
    float2 center = float2(0.09 * sin(t + stage), 0.48 + 0.035 * cos(t * 0.8 + stage));
    float2 offset = (p - center) / float2(1.65, 1.0);
    float radius = length(offset);
    float angle = atan2(offset.y, offset.x);
    float ringRadius = 0.31 + 0.025 * sin(angle * 3.0 + t)
        + 0.008 * sin(angle * 5.0 - t * 1.3);
    float distance = radius - ringRadius;
    float halo = exp(-pow(distance * 6.5, 2.0));
    float band = exp(-pow(distance * 13.5, 2.0));
    float crest = exp(-pow((distance + 0.012 * sin(angle * 4.0 - t)) * 32.0, 2.0));
    float cloud = exp(-dot(offset, offset) * 4.5);
    float ribbon = 0.5 + 0.5 * sin(angle * 2.0 - t + radius * 8.0)
        * smoothstep(0.0, 0.18, radius);
    float travelingLight = pow(0.5 + 0.5 * sin(angle * 2.0 - t * 1.8 + radius * 5.0), 3.0);
    float quiet = smoothstep(0.48, 0.78, uv.y);

    // Extend the app's ink blue into mist blue and mint, with a luminous core.
    float3 ground = mix(float3(canvas.rgb), float3(accent.rgb), (1.0 - dark) * 0.085);
    float3 blue = mix(max(float3(accentWash.rgb), ground), float3(accent.rgb), dark);
    float3 successPigment = float3(successWash.rgb);
    float accentPeak = max(accent.r, max(accent.g, accent.b));
    float successPeak = max(successPigment.r, max(successPigment.g, successPigment.b));
    float3 mint = mix(max(successPigment, ground),
                      mix(successPigment * accentPeak / max(successPeak, 0.01), blue, 0.20), dark);
    float3 tint = mix(blue, mint, smoothstep(0.15, 0.85, ribbon));
    float3 statusTint = mix(float3(successWash.rgb), float3(warningWash.rgb), blocked);
    statusTint = mix(max(statusTint, ground), statusTint, dark);
    tint = mix(tint, statusTint, max(settled * 0.16, blocked * 0.20));
    float3 light = mix(float3(surface.rgb), tint, mix(0.85, 0.92, dark));
    float3 core = mix(float3(surface.rgb), tint, mix(0.16, 0.32, dark));
    float3 result = mix(ground, tint, cloud * quiet * 0.14);
    result = mix(result, light, halo * quiet * mix(0.35, 0.22, dark));
    result = mix(result, light, band * quiet * (0.46 + 0.30 * ribbon));
    result = mix(result, core, crest * quiet * (0.12 + 0.56 * travelingLight));

    // Fixed, sub-pixel dither keeps neutral gradients smooth without animated grain.
    float grain = fract(sin(dot(position, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
    return half4(half3(result + grain / 768.0), 1.0) * color.a;
}
