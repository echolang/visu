/**
 * The lamps in what hangs in the air: rain (visu/fall.glsl) and particles (visu/particle.glsl). Meant for
 * the vertex shader, once a drop or a particle. The includer binds the clustered lights and the shadow
 * atlas (`bindClusters`) and hands over their lanes.
 */
#ifndef VISU_AIR_LIGHT_GLSL
#define VISU_AIR_LIGHT_GLSL

#include "visu/camera.glsl"
#include "visu/lights.glsl"
#include "visu/vsm_sample.glsl"

// the light of the lamps that reaches the eye from something at `rel` from it, seen at pixel `pixel`:
// `even` of it whichever way it goes, `ahead` more on toward an eye behind it. A shadow is the coarsest
// page's, which every lamp keeps, so a lamp in a room lights nothing before the house
vec3 air_lamps(vec3 rel, vec2 pixel, float depth, vec4 cluster_head, vec4 cluster_z, vec4 vsm, float even, float onward)
{
    uvec2 range = light_range(depth, cluster_head, cluster_z);
    if (range.x > range.y) {
        return vec3(0.0);
    }

    vec3 at = rel + u_camera_position.xyz;
    vec3 dir = normalize(rel);
    uint base = light_tile_base(pixel, cluster_head);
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

            if (vsm_light_fade(l, u_camera_position.xyz, vsm) > 0.0) {
                lit *= vsm_visibility(slot, l.position_radius.xyz, l.position_radius.w, at, 0.5, 0.0);
            }

            float ahead = max(dot(way, -dir), 0.0);
            sum += light_radiance(l, far, cluster_z.w) * lit * (even + onward * ahead * ahead * ahead);
        }
    }
    return sum;
}

#endif
