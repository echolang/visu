#version 450

// visu::graphics::SurfaceWeatherPass, laid over the G-buffer: puddles and snow
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 o_albedo;
layout(location = 1) out vec4 o_material;
layout(location = 2) out vec4 o_normal;

#include "visu/surface_weather.glsl"
#include "visu/rain_rings.glsl"

layout(set = 1, binding = 0) uniform sampler2D u_mask;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_position;

void main()
{
    vec4 mask = textureLod(u_mask, v_uv, 0.0);
    float white = mask.b;
    float water = mask.g * (1.0 - white);
    float over = max(white, water);
    if (over < 0.004) {
        discard;
    }

    vec3 rel = textureLod(gbuffer_position, v_uv, 0.0).xyz;
    vec2 xz = rel.xz + u_camera_position.xz;
    float pixel = length(rel) * 2.0 / (abs(u_projection[1][1]) * u_resolution.y);
    vec2 lean = vec2(0.0);
    if (water > 0.0) {
        lean = rain_rings(xz, u_time.x, u_state.w, pixel) * 0.35;
    }
    if (white > 0.0) {
        float seen = 1.0 - smoothstep(0.02, 0.15, pixel);
        vec2 drift = surface_noise(xz * 1.9).yz * 0.16 + surface_noise(xz * 9.0).yz * 0.1 * seen;
        lean = mix(lean, drift, white);
    }

    float share = white / over;
    o_albedo = vec4(vec3(0.74, 0.77, 0.82), white);
    // what a puddle hides of the ground is its roughness, all but its own
    o_material = vec4(mix(0.045, 0.72, share), 0.0, 1.0, over);
    o_normal = vec4(normalize(vec3(-lean.x, 1.0, -lean.y)), mix(water, white * 0.8, share));
}
