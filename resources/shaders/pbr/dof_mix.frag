#version 450

/**
 * Lays the lens's soft picture, gathered at half the size, over the sharp one: where a pixel's own disk
 * is wider than it, and where something near and out of focus spreads across it (dof.frag's alpha).
 */
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"

layout(set = 1, binding = 0) uniform sampler2D scene_color;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 2) uniform sampler2D soft_color;

#include "visu/dof.glsl"

// share of a disk's radius
const float EVEN = 0.1;

void main()
{
    float mine = disk(depth_at(v_uv));
    vec4 soft = textureLod(soft_color, v_uv, 0.0);
    // the neighbours the gather took still show in a bright disk: even them out over the room between two
    float wide = max(mine, soft.a * u_dof.z);
    if (wide > 6.0) {
        vec2 room = wide * EVEN / vec2(textureSize(scene_color, 0));
        float count = 1.0;
        for (int i = 0; i < 12; i++) {
            float a = float(i) * 2.39996323;
            vec2 uv = v_uv + vec2(cos(a), sin(a)) * room * sqrt((float(i) + 0.5) / 12.0);
            // never the colour of what is sharp
            float takes = smoothstep(0.2, 0.5, disk(depth_at(uv)) / wide);
            soft += textureLod(soft_color, uv, 0.0) * takes;
            count += takes;
        }
        soft /= count;
    }
    float share = max(smoothstep(0.8, 3.0, mine), smoothstep(0.02, 0.4, soft.a));
    fragment_color = vec4(mix(textureLod(scene_color, v_uv, 0.0).rgb, soft.rgb, share), 1.0);
}
