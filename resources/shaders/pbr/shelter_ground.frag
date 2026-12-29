#version 450

// visu::graphics::ShelterPass: the terrain in the shelter map, straight from its height texture
layout(location = 0) in vec2 v_uv;

#include "visu/screen.glsl"

layout(std140, set = 0, binding = 0) uniform ShelterGroundUniforms {
    // xz the world middle of the map, y its top, w half its side
    vec4 u_place;
    // the ground's size in metres in xy, its offset in zw
    vec4 u_map;
    // xyz the ground's origin, w how deep the map looks
    vec4 u_origin;
};

layout(set = 1, binding = 0) uniform sampler2D u_height;

void main()
{
    vec2 ndc = ndc_from_uv(v_uv);
    vec2 xz = u_place.xz + vec2(ndc.x, -ndc.y) * u_place.w;
    vec2 uv = (xz - u_origin.xz + u_map.zw) / u_map.xy;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
        discard;
    }

    ivec2 last = textureSize(u_height, 0) - 1;
    vec2 at = uv * vec2(last + 1) - 0.5;
    ivec2 cell = ivec2(floor(at));
    vec2 f = at - vec2(cell);
    float a = texelFetch(u_height, clamp(cell, ivec2(0), last), 0).r;
    float b = texelFetch(u_height, clamp(cell + ivec2(1, 0), ivec2(0), last), 0).r;
    float c = texelFetch(u_height, clamp(cell + ivec2(0, 1), ivec2(0), last), 0).r;
    float d = texelFetch(u_height, clamp(cell + ivec2(1, 1), ivec2(0), last), 0).r;
    float height = mix(mix(a, b, f.x), mix(c, d, f.x), f.y) + u_origin.y;
    gl_FragDepth = clamp((u_place.y - height) / u_origin.w, 0.0, 1.0);
}
