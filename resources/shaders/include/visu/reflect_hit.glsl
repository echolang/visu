/**
 * What a reflected ray meets, and its light: that of the last frame where it was on screen, else that
 * of its own maps under the key light, lamps and the probes. The includer has included
 * visu/gi_world.glsl with RAY_DETAIL and GI_PROBES and visu/reflect_frame.glsl, and declares
 * gbuffer_position, gbuffer_normal and u_light.
 */
#ifndef VISU_REFLECT_HIT_GLSL
#define VISU_REFLECT_HIT_GLSL

#include "visu/screen.glsl"
#include "visu/screen_levels.glsl"

// a picture shows leaves, not the closed shapes the light's rays make do with. `spread` is how wide the
// ray's cone gets a metre along it
RaySurface reflect_ray(vec3 from, vec3 dir, float spread)
{
    return ray_surface(from, dir, 200.0, 1.5 * ray_height_cell(), RAY_MASK_OPAQUE | RAY_MASK_CUTOUT, 0u, spread, gi_ground);
}

vec3 kept(vec2 uv, float level)
{
    ivec2 full = ivec2(u_size.xy);
    int k = clamp(int(level + 0.5), 0, SCREEN_LEVELS - 1);
    vec2 size = vec2(screen_level_size(full, k));
    vec2 at = vec2(screen_level_at(full, k)) + clamp(uv * size, vec2(0.5), size - 0.5);
    return textureLod(u_light, at / u_size.zw, 0.0).rgb;
}

// the light at `world` as the last frame showed it, a 0 where this one does not show the place
vec4 on_screen(vec3 world, vec3 n, float wide)
{
    if (u_size.z < 1.0) {
        return vec4(0.0);
    }
    vec4 clip = u_now * vec4(world, 1.0);
    vec4 was = u_kept * vec4(world, 1.0);
    if (clip.w <= 0.05 || was.w <= 0.05) {
        return vec4(0.0);
    }
    vec2 uv = uv_from_ndc(clip.xy / clip.w);
    vec2 old = uv_from_ndc(was.xy / was.w);
    if (any(lessThan(min(uv, old), vec2(0.005))) || any(greaterThan(max(uv, old), vec2(0.995)))) {
        return vec4(0.0);
    }
    vec4 there = textureLod(gbuffer_position, uv, 0.0);
    // the model rays meet is coarser than the one that is drawn
    float slack = 0.03 + 0.01 * clip.w;
    if (there.a < 0.5 || distance(there.xyz + u_eye.xyz, world) > slack) {
        return vec4(0.0);
    }
    if (dot(textureLod(gbuffer_normal, uv, 0.0).xyz, n) < 0.3) {
        return vec4(0.0);
    }
    return vec4(kept(old, log2(max(wide * u_eye.w / was.w, 1.0))), 1.0);
}

// the light `s` sends toward `back`, `wide` metres of it averaged, by `picks` lamps of those round it
vec3 hit_light(RaySurface s, vec3 back, float wide, int picks, uvec3 seed)
{
    vec4 seen = on_screen(s.at, s.normal, wide);
    if (seen.a > 0.5) {
        return seen.rgb;
    }
    vec3 glow;
    vec3 albedo = ray_surface_look(s, wide, u_look.x, glow);
    vec3 off = gi_off(s);
    // where nothing blurs what is met, one lamp picked for all of them shows as grain
    vec3 lamps = vec3(0.0);
    for (int i = 0; i < picks; i++) {
        lamps += gi_lamps_on(s, off, gi_random(uvec3(seed.xy, seed.z * 4u + uint(i))).x);
    }
    return glow + albedo * (gi_key_on(s, off) + lamps / float(picks) + gi_probe_light(s.at, s.normal, back, true).rgb);
}

#endif
