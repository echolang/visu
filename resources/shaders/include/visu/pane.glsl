/**
 * A pane of glass over the lit scene (visu::graphics::TransparentPass, GlazingUniforms): the sky
 * the open field's probe holds, less what the building round the pane keeps out, the sun's and the
 * moon's highlight through their cascades, a film of dirt, and what stands behind, blurred by the
 * roughness. Returned premultiplied: the alpha is what the scene behind loses.
 *
 * It reflects no room, lamp or neighbour: what the probe does not hold is missing. With PANE_TRACED
 * the nearest pane of a pixel does, by a ray of its own.
 */
#ifndef VISU_PANE_GLSL
#define VISU_PANE_GLSL

#include "visu/constants.glsl"
#include "visu/functions/brdf.glsl"
#include "visu/shadow.glsl"
#include "visu/cloud_shade.glsl"

layout(std140, set = 0, binding = 3) uniform GlazingUniforms {
    // xyz the way the light travels, w its strength
    vec4 u_sun_direction;
    // w 1 while lamps burn
    vec4 u_sun_color;
    vec4 u_moon_direction;
    // w 1 when the moon owns the cascades
    vec4 u_moon_color;
    vec4 u_night_ambient;
    // x the prefiltered probe's mips (0: no probe), y the blend towards its second state, z the
    // blurred scene's mips (0: none this frame), w a roughness for every pane, under 0 their own
    vec4 u_glazing;
    mat4 u_light_space[5];
    vec4 u_splits;
    // x fifth split, y enabled (2: with smooth edges)
    vec4 u_shadow;
    // the clouds' shadow map (visu/cloud_shade.glsl); all zero without clouds
    vec4 u_cloud_place;
    vec4 u_cloud_light;
};

layout(set = 1, binding = 0) uniform sampler2D u_behind;
layout(set = 1, binding = 1) uniform sampler2D u_cloud_shadow;
layout(set = 1, binding = 7) uniform samplerCube u_prefilter;
layout(set = 1, binding = 10) uniform samplerCube u_prefilter_b;
layout(set = 1, binding = 11) uniform sampler2DArray shadowmap;

#define VISU_ENCLOSURE_VIEWS_SLOT 0
// clear of the slots the scene draw binds for itself (GpuScene): 0 to 5 and 8
#define VISU_ENCLOSURE_BLOCKS_SLOT 6
#define VISU_ENCLOSURE_SHOWN_SLOT 7
#include "visu/enclosure_light.glsl"
#include "visu/pane_wave.glsl"

#ifdef PANE_TRACED
// what rays off the nearest pane found (gpu/glass_trace.comp), and where that pane is
layout(set = 1, binding = 12) uniform sampler2D u_traced;
layout(set = 1, binding = 13) uniform sampler2D u_form;
#endif

// mirrors visu::graphics::PANE_CLEAR: smoother than this the scene behind is simply blended
#define PANE_CLEAR 0.2
#define PANE_F0 0.04

vec3 pane_sky(vec3 d, float roughness)
{
    // the night probes hold no moonlit sky; the hemisphere the light pass uses stands in
    vec3 night = u_night_ambient.rgb * mix(u_night_ambient.w, 1.0, d.y * 0.5 + 0.5);
    if (u_glazing.x < 0.5) {
        return night;
    }
    float lod = roughness * (u_glazing.x - 1.0);
    return night + mix(textureLod(u_prefilter, d, lod).rgb, textureLod(u_prefilter_b, d, lod).rgb, u_glazing.y);
}

vec3 pane_sun(vec3 P, vec3 N, vec3 V, vec4 direction, vec3 tint, bool keyed, float roughness, vec3 film)
{
    vec3 L = normalize(-direction.xyz);
    float NdotL = dot(N, L);
    if (direction.w <= 0.0 || NdotL <= 0.0) {
        return vec3(0.0);
    }
    float seen = 1.0;
    if (keyed && u_shadow.y > 0.5) {
        int cascade = csm_index((u_view * vec4(P, 1.0)).z, u_splits);
        seen = 1.0 - shadow_sample(shadowmap, P, N, normalize(direction.xyz), u_light_space[cascade], cascade, u_shadow.y > 1.5);
    }
    if (keyed) {
        seen *= cloud_shade(u_cloud_shadow, u_cloud_place, u_cloud_light, P);
    }
    vec3 F;
    vec3 spec = pbr_specular(N, V, normalize(V + L), L, vec3(PANE_F0), max(roughness, 0.08), F);
    return (spec + film / PI) * tint * (direction.w * NdotL * seen);
}

// what stands behind a rough pane, from the blurred opaque scene: never another pane
vec3 pane_behind(float roughness)
{
    vec2 uv = gl_FragCoord.xy * u_resolution.zw;
    // the cone the roughness scatters into, on a target half the frame's height
    float lod = min(log2(max(roughness * roughness * u_resolution.y * 0.12, 1.0)), u_glazing.z - 1.0);
    // four taps round the middle hide the squares a single bilinear tap of a small mip shows
    vec2 step = exp2(lod) * 2.0 * u_resolution.zw * 0.5;
    return 0.25 * (textureLod(u_behind, uv + step * vec2(0.4, 0.9), lod).rgb
        + textureLod(u_behind, uv + step * vec2(-0.9, 0.4), lod).rgb
        + textureLod(u_behind, uv + step * vec2(-0.4, -0.9), lod).rgb
        + textureLod(u_behind, uv + step * vec2(0.9, -0.4), lod).rgb);
}

vec4 pane_shade(vec3 P, vec3 N, vec4 film, vec3 emissive, float own)
{
    float roughness = u_glazing.w >= 0.0 ? u_glazing.w : own;
    vec3 V = normalize(u_camera_position.xyz - P);
    vec3 R = reflect(-V, N);
    float F = fresnel_schlick_roughness(vec3(PANE_F0), max(dot(N, V), 0.0), roughness).x;
    // both faces of the pane give back their share
    float mirror = 2.0 * F / (1.0 + F);

    vec2 open = enclosure_light(P, N, R);
    vec3 light = pane_sky(R, roughness);
#ifdef PANE_TRACED
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    float dist = distance(P, u_camera_position.xyz);
    float share = 0.0;
    vec4 traced = texelFetch(u_traced, pixel, 0);
    if (abs(texelFetch(u_form, pixel, 0).w - dist) < 0.003 + 0.003 * dist) {
        share = abs(traced.a);
    }
    light = mix(light * open.y, traced.a > 0.0 ? traced.rgb : light + traced.rgb, share) * mirror;
#else
    light *= open.y * mirror;
#endif
    light += film.rgb * film.a * (pane_sky(N, 1.0) * open.x) + emissive * film.a;
    bool moonKey = u_moon_color.w > 0.5;
    light += pane_sun(P, N, V, u_sun_direction, u_sun_color.rgb, !moonKey, roughness, film.rgb * film.a);
    light += pane_sun(P, N, V, u_moon_direction, u_moon_color.rgb, moonKey, roughness, film.rgb * film.a);

    float through = (1.0 - film.a) * (1.0 - mirror);
    if (roughness <= PANE_CLEAR || u_glazing.z < 0.5) {
        return vec4(light, 1.0 - through);
    }
    return vec4(light + pane_behind(roughness) * through, 1.0);
}

#endif
