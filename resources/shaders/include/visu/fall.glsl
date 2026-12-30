/**
 * What falls (visu::graphics::FallPass): the uniform, the numbers of a drop, and the light it is in.
 */
#ifndef VISU_FALL_GLSL
#define VISU_FALL_GLSL

#include "visu/camera.glsl"
#include "visu/air_light.glsl"
#include "visu/shelter.glsl"

layout(std140, set = 0, binding = 0) uniform FallUniforms {
    // xyz where the box begins, as shares of it, w its side
    vec4 u_box;
    // xyz metres a second against the eye, w the seconds a drop is smeared over
    vec4 u_velocity;
    // x the kind, y half a drop's width in metres, z its opacity, w how hard it comes down;
    // for the sheets z how hard it rains, w how hard it snows
    vec4 u_look;
    // rgb the light from all round, w the seconds
    vec4 u_ambient;
    // rgb the sun's or the moon's, w how much goes on ahead through a drop
    vec4 u_key;
    // xyz the way to it, w pixels of the G-buffer in one of the picture
    vec4 u_toward;
    vec4 u_shelter;
    vec4 u_cluster_head;
    vec4 u_cluster_z;
    vec4 u_vsm;
};

const int FALL_DROPS = 0;
const int FALL_BUNCHES = 1;
const int FALL_SPLASHES = 2;
const int FALL_FLAKES = 3;
const int FALL_FLURRIES = 4;

vec4 fall_hash(uint n)
{
    uvec4 v = uvec4(n, n ^ 0x9E3779B9u, n * 0x85EBCA6Bu, n + 0x6A09E667u);
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.w;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v.w += v.y * v.z;
    v ^= v >> 16u;
    v.x += v.y * v.w;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v.w += v.y * v.z;
    return vec4(v & 0xFFFFFFu) / float(0x1000000);
}

// the sky and the key light in a drop seen along `dir`: it stands bright before the light
vec3 fall_daylight(vec3 dir)
{
    float ahead = max(dot(dir, u_toward.xyz), 0.0);
    float glow = 0.05 + u_key.w * pow(ahead, 6.0);
    return u_ambient.rgb * 1.15 + u_key.rgb * glow * 0.16;
}

// the lamps that reach a drop at `rel` from the eye, seen at pixel `pixel`: on through the drop, toward
// an eye behind it
vec3 fall_lamps(vec3 rel, vec2 pixel, float depth)
{
    return air_lamps(rel, pixel, depth, u_cluster_head, u_cluster_z, u_vsm, 0.03, 0.25);
}

#endif
