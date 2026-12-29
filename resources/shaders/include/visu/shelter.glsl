/**
 * What stands under a roof (visu::graphics::ShelterMap): the height of the highest thing over a spot,
 * everything seen from the eye. The includer declares `u_shelter_map` and hands over
 * `ShelterMap.place`.
 */
#ifndef VISU_SHELTER_GLSL
#define VISU_SHELTER_GLSL

#include "visu/screen.glsl"

// SHELTER_DEEP, SHELTER_HALF
const float SHELTER_DEEP = 220.0;
const float SHELTER_HALF = 64.0;

// the map's uv of a spot, and in z how surely it lies on the map
vec3 shelter_uv(vec2 xz, vec4 place)
{
    vec2 at = (xz - place.xz) * place.w;
    float rim = max(abs(at.x), abs(at.y));
    return vec3(uv_from_ndc(vec2(at.x, -at.y)), place.w > 0.0 ? 1.0 - smoothstep(0.88, 0.98, rim) : 0.0);
}

float shelter_height(float depth, vec4 place)
{
    return place.y - depth * SHELTER_DEEP;
}

#endif
