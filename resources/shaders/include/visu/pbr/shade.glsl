#ifndef PBR_SHADE_GLSL
#define PBR_SHADE_GLSL

#include "visu/functions/brdf.glsl"
#include "visu/pbr/surface.glsl"
#include "visu/constants.glsl"

/**
 * Peak channel. Cheaper than Rec.709 luma and still catches a hot sky lobe.
 */
float pbr_peak(vec3 c)
{
    return max(c.r, max(c.g, c.b));
}

/**
 * Dark dielectrics: F0 0.04 already outruns Lambert albedo/PI, so split-sum
 * IBL and GGX read as a coating. Fade spec toward diffuse as roughness
 * rises. Metals and smooth dielectrics keep their highlights, and so does a finish that
 * releases the cap: callers scale `roughness` by what is left of it.
 */
vec3 pbr_dielectric_spec_limit(vec3 spec, vec3 diffuse, float metallic, float roughness)
{
    float specL = pbr_peak(spec);
    float cap = max(pbr_peak(diffuse), 0.02);
    float scale = min(1.0, cap / max(specL, 1e-5));
    return spec * mix(1.0, scale, (1.0 - metallic) * roughness);
}

vec3 pbr_lit(in PBRSurface s, vec3 L, vec3 radiance, float NdotL)
{
    vec3 H = normalize(s.V + L);

    // energy conservation
    vec3 F;
    vec3 spec = pbr_specular(s.N, s.V, H, L, s.F0, s.roughness, F);
    vec3 kD = (vec3(1.0) - F) * (1.0 - s.metallic);
    vec3 diff = kD * s.albedo / PI;
    spec = pbr_dielectric_spec_limit(spec, diff, s.metallic, s.roughness * (1.0 - s.specular));

    return (diff + spec) * radiance * NdotL;
}

/**
 * Colour of the cloth's fibres seen edge on: its own hue, lifted halfway to white.
 */
vec3 pbr_sheen_tint(in PBRSurface s)
{
    return mix(s.albedo / max(pbr_peak(s.albedo), 1e-3), vec3(1.0), 0.5) * s.sheen;
}

/**
 * How much of a light falls on cloth: the fibres that stand up from it reach into the light a
 * little past where the weave turns away, so wool has no hard line there.
 */
float pbr_cloth_facing(in PBRSurface s, vec3 L)
{
    float x = dot(s.N, L);
    return 0.5 * (x + sqrt(x * x + 0.09 * s.sheen));
}

/**
 * Light the upright fibres of cloth scatter toward a grazing eye: the Charlie distribution at a
 * fixed sheen roughness of 0.5 with Neubelt's visibility. Added over the base lobe, for the one
 * key light only: a cloth's rim under a lamp is not worth a term in the light loop.
 */
vec3 pbr_sheen(in PBRSurface s, vec3 L, vec3 radiance)
{
    float NdotL = min(pbr_cloth_facing(s, L), 1.0);
    float NdotV = clamp(dot(s.N, s.V), 0.0, 1.0);
    float NdotH = clamp(dot(s.N, normalize(s.V + L)), 0.0, 1.0);
    // (2 + 1 / r) sin^(1 / r) / (2 PI) with r = 0.5
    float D = 4.0 * (1.0 - NdotH * NdotH) / (2.0 * PI);
    float V = 1.0 / (4.0 * max(NdotL + NdotV - NdotL * NdotV, 1e-3));
    return pbr_sheen_tint(s) * D * V * radiance * NdotL;
}

vec3 pbr_shade(in PBRSurface s, vec3 L, vec3 radiance)
{
    return pbr_lit(s, L, radiance, max(dot(s.N, L), 0.0));
}

vec3 pbr_shade_wrapped(in PBRSurface s, vec3 L, vec3 radiance, float wrap)
{
    float NdotL = max(dot(s.N, L), 0.0) + wrap * max(dot(-s.N, L), 0.0);
    return pbr_lit(s, L, radiance, NdotL);
}

/**
 * Specular direction for a spherical source: the representative point on the
 * sphere of `sourceRadius` around the light, as seen along the reflection.
 * `toLight` is the vector from the surface to the light center. A zero radius
 * falls back to that center.
 */
vec3 pbr_sphere_l(vec3 toLight, vec3 V, vec3 N, float sourceRadius)
{
    vec3 R = reflect(-V, N);
    vec3 centerToRay = dot(toLight, R) * R - toLight;
    float rayDist = length(centerToRay);
    vec3 closest = toLight;
    if (rayDist > 1e-4) {
        closest = toLight + centerToRay * clamp(sourceRadius / rayDist, 0.0, 1.0);
    }
    return normalize(closest);
}

/**
 * Diffuse from `centerDir` (surface toward the light center), specular from
 * `specDir`. `wrap` is the foliage term the sun uses.
 */
vec3 pbr_shade_sphere(in PBRSurface s, vec3 centerDir, vec3 specDir, vec3 radiance, float wrap)
{
    float NdotL = max(dot(s.N, centerDir), 0.0) + wrap * max(dot(-s.N, centerDir), 0.0);
    return pbr_lit(s, specDir, radiance, NdotL);
}

#endif
