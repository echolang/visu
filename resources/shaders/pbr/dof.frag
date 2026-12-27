#version 450

/**
 * Depth of field (visu::graphics::DepthOfField): what lies before or behind the focus spreads over
 * a disk. Each pixel gathers a spiral of its neighbours and takes one whose own disk reaches it, so
 * a sharp edge in focus stays clean against a soft ground (after Gustafsson's single pass bokeh).
 * A wide disk takes MOST neighbours farther apart; the pass before it (`deferred.dof.fill`) has then
 * spread every point over the room between them. A real lens runs both at half the size and dof_mix.frag
 * lays the result over the sharp picture.
 */
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"

layout(set = 1, binding = 0) uniform sampler2D scene_color;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_position;

#include "visu/dof.glsl"

const float GOLDEN = 2.39996323;
const float STEP = 0.9;
const float MOST = 200.0;
const float LEAST = 28.0;

void main()
{
    vec2 texel = 1.0 / vec2(textureSize(scene_color, 0));
    float here = depth_at(v_uv);
    float mine = disk(here);
    vec3 sum = textureLod(scene_color, v_uv, 0.0).rgb;
    float count = 1.0;
    float over = 0.0;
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
        float takes = smoothstep(r - 0.5, r + 0.5, reach);
        sum += mix(sum / count, color, takes);
        over += there < here * 0.98 ? takes : 0.0;
        count += 1.0;
        r += widen / r;
    }
    // alpha: how much of the disk something nearer spreads over this pixel
    fragment_color = vec4(sum / count, over / count);
}
