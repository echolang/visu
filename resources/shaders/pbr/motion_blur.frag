#version 450

/**
 * What the shutter smears (visu::graphics::MotionBlur): each pixel is averaged along the way its point
 * went since the last frame, the camera's motion out of the depth and the geometry's own out of the
 * G-buffer. A neighbour only counts where it, or the pixel, moved far enough to reach across (after
 * McGuire), so what stands still keeps its edge.
 */
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/screen.glsl"

layout(std140, set = 0, binding = 0) uniform MotionBlurUniforms {
    // this frame's jittered inverse projection-view: the depth was rasterised with it
    mat4 u_inverse_projection_view;
    // this frame's and last frame's unjittered projection-view
    mat4 u_projection_view;
    mat4 u_prev_projection_view;
    vec4 u_eye;
    // xy the picture's size, z the share of a frame the shutter is open, w the longest smear in pixels
    vec4 u_shutter;
};

layout(set = 1, binding = 0) uniform sampler2D u_scene;
layout(set = 1, binding = 1) uniform sampler2D u_depth;
layout(set = 1, binding = 2) uniform sampler2D u_velocity;

const int TAPS = 14;
const float RING = 10.0;

vec2 project(mat4 m, vec4 p)
{
    vec4 clip = m * p;
    return uv_from_ndc(clip.xy / max(clip.w, 1e-6));
}

// pixels the point under uv went while the shutter was open, and how far off it is
vec3 smear(vec2 uv)
{
    float depth = textureLod(u_depth, uv, 0.0).r;
    vec4 p = u_inverse_projection_view * vec4(ndc_from_uv(uv), depth, 1.0);
    vec3 world = p.xyz / p.w;
    float away = distance(world, u_eye.xyz);
    vec4 at = depth >= 1.0 ? vec4(world - u_eye.xyz, 0.0) : vec4(world, 1.0);
    vec2 moved = project(u_projection_view, at) - project(u_prev_projection_view, at);
    moved += textureLod(u_velocity, uv, 0.0).rg;
    vec2 v = moved * u_shutter.xy * u_shutter.z;
    float l = length(v);
    return vec3(l > u_shutter.w ? v * (u_shutter.w / l) : v, depth >= 1.0 ? 60000.0 : away);
}

void main()
{
    vec3 color = textureLod(u_scene, v_uv, 0.0).rgb;
    vec3 mine = smear(v_uv);
    // something nearer that passes close by smears over this pixel too
    vec2 way = mine.xy;
    vec2 px = 1.0 / u_shutter.xy;
    for (int i = 0; i < 4; i++) {
        vec2 off = vec2(i < 2 ? -RING : RING, (i & 1) == 0 ? -RING : RING);
        vec3 near = smear(v_uv + off * px);
        if (near.z < mine.z * 0.98 && dot(near.xy, near.xy) > dot(way, way)) {
            way = near.xy;
        }
    }

    float len = length(way);
    if (len < 0.75) {
        fragment_color = vec4(color, 1.0);
        return;
    }

    float own = length(mine.xy);
    float jitter = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    float weight = 1.0;
    vec3 sum = color;
    for (int i = 0; i < TAPS; i++) {
        float t = (float(i) + jitter) / float(TAPS) - 0.5;
        vec2 uv = v_uv + way * t * px;
        vec3 there = smear(uv);
        float reach = abs(t) * len;
        // nearer: it has to come this far by itself. farther: it is seen while this pixel moves away
        float counts = there.z < mine.z * 1.02 ? length(there.xy) : own;
        float w = clamp(counts * 0.5 - reach + 1.0, 0.0, 1.0);
        sum += textureLod(u_scene, uv, 0.0).rgb * w;
        weight += w;
    }

    fragment_color = vec4(sum / weight, 1.0);
}
