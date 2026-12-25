#version 450

// The finished frame from a scene shaded smaller than the output, when no history rebuilds it: a
// nine-tap Catmull-Rom folded into five bilinear reads, held inside what its four nearest pixels
// span so an edge gets no halo.

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 frag_color;

#include "visu/aa_uniforms.glsl"

layout(set = 1, binding = 0) uniform sampler2D u_color;

void main()
{
    vec2 rcp = u_aa_metrics.xy;
    vec2 pos = v_uv * u_aa_metrics.zw;
    vec2 centre = floor(pos - 0.5) + 0.5;
    vec2 f = pos - centre;
    vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    vec2 w3 = f * f * (-0.5 + 0.5 * f);
    vec2 w12 = w1 + w2;
    vec2 at0 = (centre - 1.0) * rcp;
    vec2 at3 = (centre + 2.0) * rcp;
    vec2 at12 = (centre + w2 / w12) * rcp;
    vec4 sum = textureLod(u_color, vec2(at12.x, at0.y), 0.0) * (w12.x * w0.y)
        + textureLod(u_color, vec2(at0.x, at12.y), 0.0) * (w0.x * w12.y)
        + textureLod(u_color, at12, 0.0) * (w12.x * w12.y)
        + textureLod(u_color, vec2(at3.x, at12.y), 0.0) * (w3.x * w12.y)
        + textureLod(u_color, vec2(at12.x, at3.y), 0.0) * (w12.x * w3.y);
    float weight = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;

    ivec2 last = ivec2(u_aa_metrics.zw + 0.5) - 1;
    ivec2 base = ivec2(centre);
    vec4 a = texelFetch(u_color, clamp(base, ivec2(0), last), 0);
    vec4 b = texelFetch(u_color, clamp(base + ivec2(1, 0), ivec2(0), last), 0);
    vec4 c = texelFetch(u_color, clamp(base + ivec2(0, 1), ivec2(0), last), 0);
    vec4 d = texelFetch(u_color, clamp(base + ivec2(1, 1), ivec2(0), last), 0);
    frag_color = clamp(sum / weight, min(min(a, b), min(c, d)), max(max(a, b), max(c, d)));
}
