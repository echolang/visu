#version 450

// the 7-wide box is separable: a horizontal pass into an r32f intermediate, then this vertical
// pass, 14 taps a pixel instead of 49 for the same average
#pragma visu variant vertical SSAO_BLUR_VERTICAL=1
// behind ssao_horizon.frag: a period of its 4 x 4 turns, and nothing from across an edge in depth
#pragma visu variant edge SSAO_BLUR_EDGE=1
#pragma visu variant edge_vertical SSAO_BLUR_EDGE=1 SSAO_BLUR_VERTICAL=1

layout(location = 0) in vec2 v_uv;
// the depth rides along between the halves only
#if defined(SSAO_BLUR_EDGE) && !defined(SSAO_BLUR_VERTICAL)
layout(location = 0) out vec2 frag_ao;
#else
layout(location = 0) out float frag_ao;
#endif

layout(set = 1, binding = 0) uniform sampler2D ssao_noisy;

void main()
{
    vec2 texel = 1.0 / vec2(textureSize(ssao_noisy, 0));
#ifdef SSAO_BLUR_VERTICAL
    vec2 step = vec2(0.0, texel.y);
#else
    vec2 step = vec2(texel.x, 0.0);
#endif
#ifdef SSAO_BLUR_EDGE
    vec2 mid = textureLod(ssao_noisy, v_uv, 0.0).rg;
    vec2 one = textureLod(ssao_noisy, v_uv - step, 0.0).rg;
    vec2 two = textureLod(ssao_noisy, v_uv + step, 0.0).rg;
    // a slanted wall changes depth evenly: follow the flatter side's slope
    float before = mid.g - one.g;
    float after = two.g - mid.g;
    float slope = abs(before) < abs(after) ? before : after;
    float sum = 0.0;
    float weights = 0.0;
    for (int i = -2; i <= 2; ++i) {
        vec2 s = textureLod(ssao_noisy, v_uv + float(i) * step, 0.0).rg;
        float off = abs(s.g - mid.g - slope * float(i)) / max(mid.g, 1e-3);
        float w = (abs(i) == 2 ? 0.5 : 1.0) * max(1.0 - off * 80.0, 0.0);
        sum += s.r * w;
        weights += w;
    }
    float ao = sum / max(weights, 1e-4);
#ifdef SSAO_BLUR_VERTICAL
    frag_ao = ao;
#else
    frag_ao = vec2(ao, mid.g);
#endif
#else
    float total = 0.0;

    // 7-wide box; the 4x4 noise tile is gone and leftover kernel
    // variance on curved surfaces is softened
    for (int i = -3; i <= 3; ++i)
    {
        total += texture(ssao_noisy, v_uv + float(i) * step).r;
    }

    frag_ao = total / 7.0;
#endif
}
