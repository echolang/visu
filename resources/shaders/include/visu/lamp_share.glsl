/**
 * How much of the lamps' light arrives at each pixel (visu::graphics::LampRays), for the light
 * pass's `lamps` variants. They look no shadow page up, so its words take that slot.
 */
#ifndef VISU_LAMP_SHARE_GLSL
#define VISU_LAMP_SHARE_GLSL

#include "visu/pbr/shade.glsl"

layout(std430, set = 2, binding = 4) readonly buffer LampShare {
    uint u_lamp_share[];
};

// x the share of a surface's light that arrives, y the share of its highlight; `size` is the image's,
// in pixels
vec2 lamp_shares(vec2 pixel, vec2 size)
{
    uvec2 p = uvec2(pixel);
    return unpackUnorm2x16(u_lamp_share[p.y * uint(size.x + 0.5) + p.x]);
}

// `pbr_shade_sphere` with each of the two taken by its own share
vec3 lamp_lit(in PBRSurface s, vec3 centerDir, vec3 specDir, vec3 radiance, float wrap, vec2 shares)
{
    float NdotL = max(dot(s.N, centerDir), 0.0) + wrap * max(dot(-s.N, centerDir), 0.0);
    vec3 F;
    vec3 spec = pbr_specular(s.N, s.V, normalize(s.V + specDir), specDir, s.F0, s.roughness, F);
    vec3 diff = (vec3(1.0) - F) * (1.0 - s.metallic) * s.albedo / PI;
    spec = pbr_dielectric_spec_limit(spec, diff, s.metallic, s.roughness * (1.0 - s.specular));
    return (diff * shares.x + spec * shares.y) * radiance * NdotL;
}

#endif
