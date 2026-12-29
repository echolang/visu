/**
 * What falls (visu::graphics::FallPass): the uniform, the numbers of a drop, and the light it is in.
 */
#ifndef VISU_FALL_GLSL
#define VISU_FALL_GLSL

#include "visu/camera.glsl"
#include "visu/lights.glsl"
#include "visu/vsm_sample.glsl"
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

// the lamps that reach a drop at `rel` from the eye, seen at pixel `pixel`. Its shadow is the coarsest
// page's, which every lamp keeps, so a lamp in a room lights nothing before the house
vec3 fall_lamps(vec3 rel, vec2 pixel, float depth)
{
    uvec2 range = light_range(depth, u_cluster_head, u_cluster_z);
    if (range.x > range.y) {
        return vec3(0.0);
    }

    vec3 at = rel + u_camera_position.xyz;
    vec3 dir = normalize(rel);
    uint base = light_tile_base(pixel, u_cluster_head);
    vec3 sum = vec3(0.0);
    for (uint w = range.x >> 5u; w <= range.y >> 5u; w++) {
        uint bits = light_word(base, w, range);
        while (bits != 0u) {
            uint bit = uint(findLSB(bits));
            bits &= bits - 1u;
            uint slot = light_slot(w * 32u + bit);
            LightGpu l = u_lights[slot];
            vec3 from = at - l.position_radius.xyz;
            float far = length(from);
            if (far >= l.position_radius.w) {
                continue;
            }

            vec3 way = from / max(far, 0.01);
            float lit = light_cone(l, way);
            if (lit <= 0.0) {
                continue;
            }

            if (vsm_light_fade(l, u_camera_position.xyz, u_vsm) > 0.0) {
                lit *= vsm_visibility(slot, l.position_radius.xyz, l.position_radius.w, at, 0.5, 0.0);
            }

            // on through the drop, toward an eye behind it
            float ahead = max(dot(way, -dir), 0.0);
            sum += light_radiance(l, far, u_cluster_z.w) * lit * (0.03 + 0.25 * ahead * ahead * ahead);
        }
    }
    return sum;
}

#endif
