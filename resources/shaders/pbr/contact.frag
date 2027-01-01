#version 450

// visu::graphics::ContactShadowPass: what stands within a hand's breadth between a pixel and the key
// light, looked for on the screen: a stone on its ground, a clod beside its furrow. Shadow maps and
// traced rays know the ground without what is raised on it. Written to the alpha of the G-buffer's
// normal, laid over the share the clouds hold back.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"
#include "visu/gbuffer_id.glsl"
#include "visu/screen.glsl"

layout(std140, set = 0, binding = 0) uniform ContactShadowUniforms {
    // xyz toward the key light, w how dark a shadow gets
    vec4 u_key;
    // x metres from the eye it is whole, y metres it is gone at, z metres toward the light
    vec4 u_range;
};

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_id;

const int STEPS = 8;

// leaves and blades would speckle, people have maps of their own
bool solid(vec2 uv)
{
    uint id = gbuffer_id_decode(textureLod(gbuffer_id, uv, 0.0).r);
    return id == GBUFFER_ID_OPAQUE || id == GBUFFER_ID_TERRAIN;
}

void main()
{
    vec4 position = textureLod(gbuffer_position, v_uv, 0.0);
    float dist = length(position.xyz);
    if (position.a < 0.5 || dist >= u_range.y || !solid(v_uv)) {
        discard;
    }

    // places are half floats: from two metres on they come in steps of 2 mm, from four in 4 mm
    vec3 off = abs(position.xyz);
    float grain = exp2(floor(log2(max(max(off.x, off.y), max(off.z, 0.001)))) - 10.0);
    float dither = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))
        + dot(u_jitter.xy * u_resolution.xy, vec2(3.65, 1.55)));

    // the way to the light in clip space, where it is straight; w is the depth along the view
    vec4 from = u_projection_view * vec4(position.xyz + u_camera_position.xyz, 1.0);
    vec4 along = u_projection_view * vec4(u_key.xyz, 0.0);
    vec3 ahead = -vec3(u_view[0][2], u_view[1][2], u_view[2][2]);
    float held = 0.0;
    for (int i = 0; i < STEPS; i++) {
        float k = (float(i) + dither) / float(STEPS);
        float t = u_range.z * k * k + 0.002 + grain;
        vec4 clip = from + along * t;
        vec2 uv = uv_from_ndc(clip.xy / max(clip.w, 1e-3));
        if (clip.w <= 0.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
            break;
        }
        vec4 there = textureLod(gbuffer_position, uv, 0.0);
        float gap = clip.w - dot(there.xyz, ahead) - grain;
        // nobody knows how thick a thing is: what lies far before the way is not on it
        float deep = 0.05 + t * 0.6;
        float hit = smoothstep(0.001 + t * 0.03, 0.004 + t * 0.08, gap) * (1.0 - smoothstep(deep * 0.6, deep, gap));
        // the last stretch fades, or the shadow of what is taller ends in a line
        hit *= 1.0 - smoothstep(0.7, 1.0, k);
        // most samples end here, before the second read
        if (hit <= held || there.a < 0.5 || !solid(uv)) {
            continue;
        }
        held = hit;
        if (held > 0.98) {
            break;
        }
    }

    fragment_color = vec4(0.0, 0.0, 0.0, held * u_key.w * (1.0 - smoothstep(u_range.x, u_range.y, dist)));
}
