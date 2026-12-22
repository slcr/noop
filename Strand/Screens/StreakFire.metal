#include <metal_stdlib>
using namespace metal;

// The streak's fire: tongues that rise round a disc and meet above it, with a few sparks. Lengths are in disc
// radii, with y up and the disc's middle at the origin.

static float cellValue(float2 cell) {
    float3 q = fract(float3(cell.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

/// Smooth noise from 0 to 1.
static float softNoise(float2 p) {
    float2 cell = floor(p), f = fract(p);
    float2 w = f * f * f * (f * (f * 6 - 15) + 10);
    float low = mix(cellValue(cell), cellValue(cell + float2(1, 0)), w.x);
    float high = mix(cellValue(cell + float2(0, 1)), cellValue(cell + 1), w.x);
    return mix(low, high, w.y);
}

/// `reach` is how far the highest tongue rises over the disc. `pale`, `mid` and `deep` run from the root to the tip.
[[ stitchable ]] half4 streakFire(float2 position, half4 current, float2 middle, float radius, float reach,
                                  float time, float sparks, half4 pale, half4 mid, half4 deep) {
    float2 p = (position - middle) / radius;
    p.y = -p.y;
    float distance = length(p);
    float outside = distance - 1;
    float up = p.y / max(distance, 0.001);

    // Tongues lean towards the middle as they rise, so together they close to a flame.
    float rise = max(p.y, 0.0);
    float x = p.x * (1 + 0.55 * max(outside, 0.0)) + 0.16 * sin(time * 1.9 + rise * 3.1) * max(outside, 0.0);

    // How high each place burns right now: broad tongues that wander, with quicker small ones between them.
    float broad = softNoise(float2(x * 2.7 + 9, time * 0.9));
    float narrow = softNoise(float2(x * 6.0 - time * 0.3, time * 1.7 + 40));
    float tongue = 0.6 * smoothstep(0.1, 0.9, broad) + 0.4 * smoothstep(0.1, 0.9, narrow);
    float crown = smoothstep(-0.55, 0.95, up);
    float height = reach * (0.08 + crown * crown * (0.38 + 0.62 * tongue)) * (1 - 0.3 * abs(p.x) * crown)
        * (1 - 0.92 * smoothstep(0.9, 1.3, abs(p.x)));

    // Rising turbulence eats into the edge, more towards the tips.
    float2 flow = float2(x * 3.6, p.y * 1.5 - time * 2.4);
    flow.x += 0.7 * (softNoise(flow * 0.8 + 17) - 0.5);
    float ragged = 0.65 * softNoise(flow) + 0.35 * softNoise(flow * 2.3 + 5);
    float along = max(outside, 0.0) / max(height, 0.001);
    float heat = 1 - along - (ragged - 0.38) * (0.3 + 0.95 * along);

    float body = smoothstep(0.0, 0.22, heat);
    half3 color = mix(deep.rgb, mid.rgb, half(smoothstep(0.1, 0.62, heat)));
    color = mix(color, pale.rgb, half(smoothstep(0.6, 0.98, heat)));

    // A soft glow beyond the tongues.
    float glow = 0.30 * exp(-max(outside - height * 0.55, 0.0) * 4.5) * (0.35 + 0.65 * crown);
    float alpha = max(body, glow);
    color = mix(deep.rgb, color, half(body));

    for (int i = 0; i < 6; i++) {
        float seed = cellValue(float2(i, 3.7));
        float turn = time * (0.32 + 0.25 * seed) + seed * 7;
        float life = fract(turn);
        float lane = cellValue(float2(i, floor(turn))) * 1.5 - 0.75;
        float2 at = float2(lane * (1 - 0.35 * life) + 0.09 * sin(turn * 11 + seed * 6), 0.75 + life * (reach + 0.55));
        float spark = smoothstep(0.055 * (1.1 - life), 0.0, length(p - at)) * smoothstep(0.0, 0.25, life)
            * smoothstep(1.0, 0.6, life) * sparks;
        color = mix(color, mid.rgb, half(spark));
        alpha = max(alpha, spark);
    }
    // Never a hard edge where the drawing area ends.
    alpha *= smoothstep(reach + 1.75, reach + 1.35, p.y) * smoothstep(1.75, 1.45, abs(p.x)) * smoothstep(-1.75, -1.4, p.y);
    return half4(clamp(color, 0.0h, 1.0h) * half(alpha), half(alpha));
}
