#include <metal_stdlib>
using namespace metal;

// The Live screen's heart: a glossy body that squeezes with every heartbeat and sends out one ring per beat.
// Lengths are in half heart widths, with y up and the heart's middle at the origin.

static float heartCell(float2 cell) {
    float3 q = fract(float3(cell.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

static float heartNoise(float2 p) {
    float2 cell = floor(p), f = fract(p);
    float2 w = f * f * f * (f * (f * 6 - 15) + 10);
    float low = mix(heartCell(cell), heartCell(cell + float2(1, 0)), w.x);
    float high = mix(heartCell(cell + float2(0, 1)), heartCell(cell + 1), w.x);
    return mix(low, high, w.y);
}

/// The squeeze `age` seconds after a beat: the strong first sound and the weaker second one.
static float heartSqueeze(float age, float gap) {
    float quick = sqrt(clamp(gap, 0.25, 1.0));
    float first = max(age, 0.0) / (0.075 * quick);
    float second = max(age - 0.27 * clamp(gap, 0.25, 1.0), 0.0) / (0.09 * quick);
    return first * exp(1 - first) + 0.45 * second * exp(1 - second);
}

/// A sphere, bent until its outline is a heart. Below 1 is inside.
static float2 heartBend(float2 p) {
    float x = sqrt(p.x * p.x + 0.012);
    return float2(p.x, 0.267 + 1.2 * p.y - x * sqrt(max(1.3333 - x, 0.0)));
}

/// Distance to a flat heart, for the rings. After Inigo Quilez.
static float heartDistance(float2 p) {
    p = float2(abs(p.x), p.y + 1.01) / 1.73;
    if (p.x + p.y > 1) { return (length(p - float2(0.25, 0.75)) - 0.35355) * 1.73; }
    float2 a = p - float2(0, 1), b = p - 0.5 * max(p.x + p.y, 0.0);
    return sqrt(min(dot(a, a), dot(b, b))) * sign(p.x - p.y) * 1.73;
}

/// `ages` are the seconds since each recent beat, newest first. `gap` is the time from this beat to the next.
[[ stitchable ]] half4 liveHeart(float2 position, half4 current, float2 middle, float unit, float time, float gap,
                                 device const float *ages, int count, half4 pale, half4 mid, half4 deep) {
    float2 p = (position - middle) / unit;
    p.y = -p.y;

    // The squeeze runs up from the tip, so the body wobbles instead of only growing.
    float squeeze = count > 0 ? heartSqueeze(ages[0] - 0.035 * (p.y + 1), gap) : 0;
    float2 q = p / (1 + float2(0.075, 0.055) * squeeze);

    float2 bent = heartBend(q);
    float inside = dot(bent, bent);
    float e = 0.004;
    float2 slope = float2(dot(heartBend(q + float2(e, 0)), heartBend(q + float2(e, 0))),
                          dot(heartBend(q + float2(0, e)), heartBend(q + float2(0, e)))) - inside;
    slope /= e;
    float edge = (inside - 1) / max(length(slope), 0.001) * unit;
    float body = clamp(0.5 - edge * 1.5, 0.0, 1.0);

    half3 color = mid.rgb;
    float alpha = 0;

    // One ring per beat, so the space between two rings is the time between two heartbeats.
    float outside = heartDistance(p);
    for (int i = 0; i < count; i++) {
        float reach = 0.40 * ages[i];
        float left = clamp(1 - reach / 0.80, 0.0, 1.0);
        float off = abs(outside - reach);
        float line = smoothstep(0.016 + 0.014 * reach, 0.004, off) + 0.28 * exp(-off * 16);
        alpha = max(alpha, line * left * left * 0.75 * smoothstep(0.02, 0.16, reach));
    }
    // They fade before they reach the title, the zones and the card's edge.
    alpha *= smoothstep(1.45, 1.2, abs(p.x)) * smoothstep(1.32, 1.0, p.y) * smoothstep(-1.36, -1.08, p.y);
    // The light the body throws round itself, brighter on the beat.
    alpha = max(alpha, (0.20 + 0.22 * squeeze) * exp(-max(outside, 0.0) * 5.5) * smoothstep(1.45, 1.1, abs(p.x)));

    if (body > 0) {
        float depth = 2 - q.y;
        float z = sqrt(max(1 - inside, 0.0)) / depth;
        float3 normal = normalize(float3(slope, 2 * z * depth * depth));

        // Slow liquid under the surface.
        float2 flow = q * 1.5 + 0.9 * float2(heartNoise(q * 1.3 + time * 0.16), heartNoise(q * 1.3 + 31 - time * 0.13));
        float swirl = heartNoise(flow + 11);

        float light = 0.5 + 0.5 * dot(normal, normalize(float3(-0.5, 0.72, 0.5)));
        float tone = clamp(light * 0.98 + (swirl - 0.5) * 0.55 + 0.10 * squeeze - 0.10
                           // Calmer behind the number, so it always reads.
                           - 0.34 * exp(-dot(q - float2(0, 0.12), q - float2(0, 0.12)) * 5), 0.0, 1.0);
        half3 skin = mix(deep.rgb, mid.rgb, half(smoothstep(0.12, 0.62, tone)));
        skin = mix(skin, pale.rgb, half(smoothstep(0.66, 1.0, tone)));

        // Light that comes through the far rim, and a soft gloss on the lit lobe.
        float rim = pow(1 - normal.z, 2.6) * smoothstep(-0.2, 0.9, dot(normal.xy, normalize(float2(0.6, -0.8))));
        skin = mix(skin, pale.rgb, half(0.60 * rim));
        float gloss = pow(max(dot(normal, normalize(float3(-0.42, 0.62, 0.95))), 0.0), 46.0);
        skin = mix(skin, half3(1), half(0.55 * gloss * smoothstep(0.05, -0.25, q.x)));

        skin += half((heartCell(floor(position * 2)) - 0.5) * 0.075);
        color = mix(color, skin, half(body));
        alpha = mix(alpha, 1.0, body);
    }
    return half4(clamp(color, 0.0h, 1.0h) * half(alpha), half(alpha));
}
