#version 450

// visu::graphics::ParticlePass: the frame, with the soft particles of the smaller picture over it. A pixel
// takes those of its four neighbours there that looked at something as far off as it does, so smoke ends
// at the edge of a wall and not beside it
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 o_color;

#include "visu/particle_view.glsl"

layout(set = 1, binding = 0) uniform sampler2D u_scene;
layout(set = 1, binding = 1) uniform sampler2D u_position;
layout(set = 1, binding = 2) uniform sampler2D u_soft;

float away(vec2 uv)
{
    vec4 at = textureLod(u_position, uv, 0.0);
    return at.a > 0.5 ? length(at.xyz) : 1e4;
}

void main()
{
    vec4 scene = textureLod(u_scene, v_uv, 0.0);
    if (u_ambient.w < 0.5) {
        o_color = scene;
        return;
    }

    vec2 size = vec2(textureSize(u_soft, 0));
    vec2 p = v_uv * size - 0.5;
    vec2 base = floor(p);
    vec2 f = p - base;
    ivec2 last = ivec2(size) - 1;
    vec4 t[4];
    t[0] = texelFetch(u_soft, clamp(ivec2(base), ivec2(0), last), 0);
    t[1] = texelFetch(u_soft, clamp(ivec2(base) + ivec2(1, 0), ivec2(0), last), 0);
    t[2] = texelFetch(u_soft, clamp(ivec2(base) + ivec2(0, 1), ivec2(0), last), 0);
    t[3] = texelFetch(u_soft, clamp(ivec2(base) + ivec2(1, 1), ivec2(0), last), 0);
    vec4 most = max(max(t[0], t[1]), max(t[2], t[3]));
    if (max(max(most.r, most.g), max(most.b, most.a)) <= 0.0) {
        o_color = scene;
        return;
    }

    float mine = away(v_uv);
    vec4 sum = vec4(0.0);
    float whole = 0.0;
    for (int i = 0; i < 4; i++) {
        vec2 o = vec2(i & 1, i >> 1);
        vec2 share = mix(1.0 - f, f, o);
        float gap = abs(away((base + o + 0.5) / size) - mine) / max(mine, 0.1);
        float w = (share.x * share.y + 0.001) / (0.01 + gap);
        sum += t[i] * w;
        whole += w;
    }
    vec4 soft = sum / whole;
    o_color = vec4(scene.rgb * (1.0 - soft.a) + soft.rgb, scene.a);
}
