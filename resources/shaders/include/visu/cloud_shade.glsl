/**
 * The clouds' shadow at a point of the land: one fetch of the shadow map, which holds the share of
 * the key light one tile of the layer lets through along that light, seen from the layer's base.
 * The map repeats and the wind only moves where it is read, so a frame whose light stands still
 * draws nothing new.
 */
#ifndef VISU_CLOUD_SHADE_GLSL
#define VISU_CLOUD_SHADE_GLSL

/**
 * The share of the key light that reaches `world`. `place`: xy the map's shift, z one over its
 * side, w the base height; `light`: xy metres the light moves sideways per metre it falls, z how
 * much of a shadow is taken (0: none and no fetch). Mirrors visu::graphics::CloudShadeUniforms.
 */
float cloud_shade(sampler2D map, vec4 place, vec4 light, vec3 world)
{
    if (light.z <= 0.0) {
        return 1.0;
    }
    vec2 at = world.xz + light.xy * (place.w - world.y);
    return 1.0 - light.z * (1.0 - textureLod(map, at * place.z + place.xy, 0.0).r);
}

#endif
