/**
 * What the three shaders of visu::graphics::SurfaceWeatherPass share. The mask: r wet, g under a puddle,
 * b under snow, a how much water the surface takes in.
 */
#ifndef VISU_SURFACE_WEATHER_GLSL
#define VISU_SURFACE_WEATHER_GLSL

#include "visu/camera.glsl"

layout(std140, set = 0, binding = 0) uniform SurfaceUniforms {
    // x wetness, y puddles, z snow, w the rings of the rain
    vec4 u_state;
    vec4 u_shelter;
    // x the seconds
    vec4 u_time;
};

float surface_hash(ivec2 p)
{
    uvec2 q = uvec2(p) * uvec2(1597334673u, 3812015801u);
    uint n = (q.x ^ q.y) * 1597334673u;
    n ^= n >> 15u;
    return float(n & 0xffffu) * (1.0 / 65535.0);
}

// value noise 0..1, with its slope in yz
vec3 surface_noise(vec2 p)
{
    vec2 cell = floor(p);
    vec2 f = p - cell;
    vec2 u = f * f * (3.0 - 2.0 * f);
    vec2 du = 6.0 * f * (1.0 - f);
    ivec2 i = ivec2(cell);
    float a = surface_hash(i);
    float b = surface_hash(i + ivec2(1, 0));
    float c = surface_hash(i + ivec2(0, 1));
    float d = surface_hash(i + ivec2(1, 1));
    float k = a - b - c + d;
    return vec3(a + (b - a) * u.x + (c - a) * u.y + k * u.x * u.y, du * (vec2(b - a, c - a) + k * u.yx));
}

#endif
