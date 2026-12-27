#version 450

/**
 * Depth of field (visu::graphics::DepthOfField): what lies before or behind the focus spreads over
 * a disk. Each pixel gathers a spiral of its neighbours and takes one whose own disk reaches it, so
 * a sharp edge in focus stays clean against a soft ground (after Gustafsson's single pass bokeh).
 * A wide disk takes MOST neighbours farther apart; the pass before it (`deferred.dof.fill`) has then
 * spread every point over the room between them.
 */
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"

layout(set = 1, binding = 0) uniform sampler2D scene_color;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_position;

layout(std140, set = 0, binding = 0) uniform Dof {
    // x metres in focus, y how strongly it falls off, z the largest disk in pixels, w half the
    // metres round the focus that stay sharp
    vec4 u_dof;
};

const float GOLDEN = 2.39996323;
const float STEP = 0.9;
const float MOST = 320.0;
const float LEAST = 28.0;

float depth_at(vec2 uv)
{
    vec4 p = textureLod(gbuffer_position, uv, 0.0);
    return p.a < 0.5 ? 20000.0 : max(-(mat3(u_view) * p.xyz).z, 0.02);
}

// the radius of a point's disk in pixels
float disk(float depth)
{
    float away = max(abs(depth - u_dof.x) - u_dof.w, 0.0);
    return min(away / depth * u_dof.y, 1.0) * u_dof.z;
}

void main()
{
    vec2 texel = 1.0 / vec2(textureSize(scene_color, 0));
    float here = depth_at(v_uv);
    float mine = disk(here);
    vec3 sum = textureLod(scene_color, v_uv, 0.0).rgb;
    float count = 1.0;
    // the turns widen so that each neighbour stands for the same share of the disk
    float turn = u_dof.z * u_dof.z * 0.5;
    float widen = max(min(STEP * 3.0, turn / LEAST), turn / MOST);
    float r = widen < STEP * 3.0 ? sqrt(widen) : max(STEP, sqrt(widen) * 0.54);
    for (float a = 0.0; r < u_dof.z; a += GOLDEN) {
        vec2 uv = v_uv + vec2(cos(a), sin(a)) * texel * r;
        float there = depth_at(uv);
        float reach = disk(there);
        // what lies behind this pixel may not spill over it wider than its own disk
        if (there > here) {
            reach = min(reach, mine * 2.0);
        }
        vec3 color = textureLod(scene_color, uv, 0.0).rgb;
        sum += mix(sum / count, color, smoothstep(r - 0.5, r + 0.5, reach));
        count += 1.0;
        r += widen / r;
    }
    fragment_color = vec4(sum / count, 1.0);
}
