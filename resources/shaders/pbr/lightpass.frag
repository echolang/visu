#version 450

#pragma visu variant ibl USE_IBL=1
#pragma visu variant env_cubemap USE_ENV_CUBEMAP=1
// a frame whose light table holds a lit spot: the cone costs the whole pass registers, so a
// frame of lights that shine every way runs without it
#pragma visu variant spot VISU_SPOTS=1
#pragma visu variant ibl_spot USE_IBL=1 VISU_SPOTS=1
#pragma visu variant env_cubemap_spot USE_ENV_CUBEMAP=1 VISU_SPOTS=1
// a frame with ray-traced key light shadows (visu::graphics::RayShadows): within its range the
// traced visibility replaces the cascades, which then only run where it fades out
#pragma visu variant rtshadow VISU_RTSHADOW=1
#pragma visu variant ibl_rtshadow USE_IBL=1 VISU_RTSHADOW=1
#pragma visu variant env_cubemap_rtshadow USE_ENV_CUBEMAP=1 VISU_RTSHADOW=1
#pragma visu variant spot_rtshadow VISU_SPOTS=1 VISU_RTSHADOW=1
#pragma visu variant ibl_spot_rtshadow USE_IBL=1 VISU_SPOTS=1 VISU_RTSHADOW=1
#pragma visu variant env_cubemap_spot_rtshadow USE_ENV_CUBEMAP=1 VISU_SPOTS=1 VISU_RTSHADOW=1

// people once more over their pixels (visu::graphics::PeoplePass): skin, hair and eyes lit as what
// they are, skin's diffuse light apart so it can be spread
#pragma visu variant people_ibl VISU_PEOPLE=1 USE_IBL=1
#pragma visu variant people_ibl_spot VISU_PEOPLE=1 USE_IBL=1 VISU_SPOTS=1

// a frame whose diffuse surroundings are traced (visu::graphics::TracedLight): one texture holds all
// of them, the maps' light of what lies past the traced range included
#pragma visu variant ibl_rtgi USE_IBL=1 VISU_RTGI=1
#pragma visu variant ibl_spot_rtgi USE_IBL=1 VISU_SPOTS=1 VISU_RTGI=1
#pragma visu variant ibl_rtshadow_rtgi USE_IBL=1 VISU_RTSHADOW=1 VISU_RTGI=1
#pragma visu variant ibl_spot_rtshadow_rtgi USE_IBL=1 VISU_SPOTS=1 VISU_RTSHADOW=1 VISU_RTGI=1
#pragma visu variant people_ibl_rtgi VISU_PEOPLE=1 USE_IBL=1 VISU_RTGI=1
#pragma visu variant people_ibl_spot_rtgi VISU_PEOPLE=1 USE_IBL=1 VISU_SPOTS=1 VISU_RTGI=1

// a frame whose lamp shadows are traced (visu::graphics::LampRays): every lamp is shaded as ever and
// the share of their light that arrives is known by the pixel, so no shadow page is looked up
#pragma visu variant ibl_lamps USE_IBL=1 VISU_LAMPS=1
#pragma visu variant ibl_spot_lamps USE_IBL=1 VISU_SPOTS=1 VISU_LAMPS=1
#pragma visu variant ibl_rtshadow_lamps USE_IBL=1 VISU_RTSHADOW=1 VISU_LAMPS=1
#pragma visu variant ibl_spot_rtshadow_lamps USE_IBL=1 VISU_SPOTS=1 VISU_RTSHADOW=1 VISU_LAMPS=1
#pragma visu variant people_ibl_lamps VISU_PEOPLE=1 USE_IBL=1 VISU_LAMPS=1
#pragma visu variant people_ibl_spot_lamps VISU_PEOPLE=1 USE_IBL=1 VISU_SPOTS=1 VISU_LAMPS=1
#pragma visu variant ibl_rtgi_lamps USE_IBL=1 VISU_RTGI=1 VISU_LAMPS=1
#pragma visu variant ibl_spot_rtgi_lamps USE_IBL=1 VISU_SPOTS=1 VISU_RTGI=1 VISU_LAMPS=1
#pragma visu variant ibl_rtshadow_rtgi_lamps USE_IBL=1 VISU_RTSHADOW=1 VISU_RTGI=1 VISU_LAMPS=1
#pragma visu variant ibl_spot_rtshadow_rtgi_lamps USE_IBL=1 VISU_SPOTS=1 VISU_RTSHADOW=1 VISU_RTGI=1 VISU_LAMPS=1
#pragma visu variant people_ibl_rtgi_lamps VISU_PEOPLE=1 USE_IBL=1 VISU_RTGI=1 VISU_LAMPS=1
#pragma visu variant people_ibl_spot_rtgi_lamps VISU_PEOPLE=1 USE_IBL=1 VISU_SPOTS=1 VISU_RTGI=1 VISU_LAMPS=1

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;
#ifdef VISU_PEOPLE
layout(location = 1) out vec4 fragment_skin;
#endif

#include "visu/camera.glsl"
#include "visu/constants.glsl"
#include "visu/functions/gamma_corr.glsl"
#include "visu/functions/brdf.glsl"
#include "visu/gbuffer_uniform.glsl"
#include "visu/pbr/surface.glsl"
#include "visu/pbr/shade.glsl"
#include "visu/leaf.glsl"
#include "visu/shadow.glsl"
#ifdef VISU_PEOPLE
#include "visu/people_light.glsl"
#endif

#define VISU_AERIAL_SLOT 14
#define VISU_FOG_RAYS
#include "visu/fog.glsl"
#include "visu/light_gpu.glsl"

layout(std140, set = 0, binding = 2) uniform LightUniforms {
    // xyz direction the sun travels, w intensity
    vec4 u_sun_direction;
    vec4 u_sun_color;
    // x prefiltered mip count, y environment mip count, z blend towards the second IBL state,
    // w 1 when the occlusion carries the enclosure's light (visu::graphics::EnclosurePass)
    vec4 u_ibl;
    mat4 u_light_space[5];
    vec4 u_splits;
    // x fifth split, y enabled (2: with smooth edges), z cascade tint, w 1 picks the cascade from world position
    vec4 u_shadow;
    // xyz direction the moon's light travels, w intensity
    vec4 u_moon_direction;
    // rgb moon colour, w 1 when the moon owns the shadow cascades
    vec4 u_moon_color;
    // rgb night sky ambient from above, w ground bounce share
    vec4 u_night_ambient;
    // x visible lights, y tile pixels, z tiles across, w mask words
    vec4 u_cluster_head;
    // x near, y slices per log2 metre, z slices, w seconds for the flicker
    vec4 u_cluster_z;
    // x 1 when the shadow atlas is bound, y its mip bias, z 1 paints the debug view, w the
    // shadow distance
    vec4 u_vsm;
    // x 1 when occlusion dims the ambient light only, y 1 when ambient reflections take theirs from
    // the view and the gloss, z how much light leaves let through (0: the plain wrap), w the metres
    // toward the light past which a shadow is no longer the leaf's own crown's
    vec4 u_shade;
#ifdef VISU_RTGI
    // where the clouds' shadow is read, which this pass finds in the G-buffer
    vec4 u_cloud_place;
    vec4 u_cloud_light;
    // x how much of the occlusion counts on light that was traced
    vec4 u_traced;
#endif
};

#include "visu/lights.glsl"
#ifdef VISU_LAMPS
#include "visu/lamp_share.glsl"
#else
#include "visu/vsm_sample.glsl"
#endif

#ifdef USE_ENV_CUBEMAP
layout(set = 1, binding = 6) uniform samplerCube environment_cubemap;
#endif

#ifdef USE_IBL
#ifdef VISU_RTGI
// rgb the light that arrives from all round, irradiance over pi, a the share of it that was traced
layout(set = 1, binding = 6) uniform sampler2D traced_light;
#else
layout(set = 1, binding = 6) uniform samplerCube ibl_irradiance_map;
layout(set = 1, binding = 9) uniform samplerCube ibl_irradiance_map_b;
#endif
layout(set = 1, binding = 7) uniform samplerCube ibl_prefilter_map;
layout(set = 1, binding = 8) uniform sampler2D ibl_brdf_lut;
layout(set = 1, binding = 10) uniform samplerCube ibl_prefilter_map_b;
#endif

#ifdef VISU_PEOPLE
// what people_shadow.frag found: r the share of the key light that arrives, g the share that arrives
// on the far side of thin skin
layout(set = 1, binding = 11) uniform sampler2D people_shadow;
#else
layout(set = 1, binding = 11) uniform sampler2DArray shadowmap;
#endif

#ifdef VISU_RTSHADOW
// the key light's denoised traced visibility (r) and the share of it to take (g: 1 inside the
// range, fading to 0 at its edge, 0 where nothing was traced)
layout(set = 1, binding = 13) uniform sampler2D rtshadow;
#endif

int csm_pick(vec3 world)
{
    if (u_shadow.w > 0.5) {
        return csm_index_world(world, u_light_space);
    }
    float view_z = (u_view * vec4(world, 1.0)).z;
    return csm_index(view_z, u_splits);
}

// the share of the sun a crown spreads among its own leaves, by channel, and how much of the sky a
// leaf inside it still mirrors
const vec3 LEAF_GLOW = vec3(0.115, 0.125, 0.050);
const float LEAF_MIRROR = 0.35;

void main()
{
    // nothing was drawn here; leave the target for the skybox. The position texel carries the
    // coverage, so a sky pixel leaves before the other six attachments are read
    vec4 position = gbuffer_position_at(v_uv);
    if (position.a < 0.5) {
        discard;
    }

#ifdef VISU_PEOPLE
    uint person = gbuffer_id_decode(texture(gbuffer_id, v_uv).r);
    if (person < GBUFFER_ID_SKIN || person > GBUFFER_ID_CLOTH) {
        discard;
    }
#endif
    GBuffer gbuffer = gbuffer_make(v_uv, position);

    PBRSurface s = pbr_surface_make(gbuffer, u_camera_position.xyz);
    vec3 Lo = vec3(0.0);
    vec3 transmitted = vec3(0.0);
#ifdef VISU_PEOPLE
    people_begin(gbuffer, u_sun_color.w, s);
#endif

    if (gbuffer.id == GBUFFER_ID_UNLIT) {
        fragment_color = vec4(fog_apply_rays(s.emissive, gbuffer.relative, v_uv), 1.0);
        return;
    }

    // the cascades belong to whichever of sun and moon is brighter; the other goes unshadowed
    bool moonKey = u_moon_color.w > 0.5;
    bool crown = gbuffer.id == GBUFFER_ID_FOLIAGE && u_shade.z > 0.0;
    float wrap = crown ? 0.0 : gbuffer_id_wrap(gbuffer.id);
    float thickness = crown ? 0.0 : gbuffer_id_thickness(gbuffer.id);
    // a surface that light from behind reaches too: cloth, leaves, grass. Any other takes nothing from a
    // light it faces away from, so nobody asks for the shadow there
    bool through_lit = crown || wrap > 0.0 || thickness > 0.0;
#ifdef VISU_PEOPLE
    vec3 seen_key = texture(people_shadow, v_uv).rgb;
    vec2 key = seen_key.rg * gbuffer.sunlit;
    float thick = 1.0 - seen_key.b;
    g_slab = seen_key.b > 0.0 ? thick * thick * SKIN_SLAB_MOST * 1000.0 : -1.0;
    float keyVis = key.x;
    float through = key.y;
#else
    float keyVis = 1.0;
    vec3 keyDir = moonKey ? u_moon_direction.xyz : u_sun_direction.xyz;
    vec3 toKey = -normalize(keyDir);
    // a pictured crown is shaded by its own leaves the more the deeper they lie. The solid that throws
    // its shadow is far too plain to say it: look for shadow from where the light comes in
    float wayOut = 0.0;
    if (gbuffer.crown > 0.0) {
        wayOut = leaf_way_out(s.N, toKey, leaf_unpack(gbuffer.finish).y);
    }
    bool keyed = u_shadow.y > 0.5 && (through_lit || s.sheen > 0.0 || dot(s.N, keyDir) < 0.0);
#ifdef VISU_RTSHADOW
    vec2 traced = texture(rtshadow, v_uv).rg;
    traced.y = gbuffer.crown > 0.0 ? 0.0 : traced.y;
    if (keyed && traced.y < 1.0) {
#else
    if (keyed) {
#endif
        vec3 at = s.P + toKey * (wayOut * gbuffer.crown);
        int cascade = csm_pick(at);
        keyVis = 1.0 - shadow_sample(
            shadowmap,
            at,
            gbuffer.crown > 0.0 ? toKey : s.N,
            normalize(keyDir),
            u_light_space[cascade],
            cascade,
            u_shadow.y > 1.5
        );
    }
#ifdef VISU_RTSHADOW
    keyVis = mix(keyVis, traced.x, traced.y);
#endif
    keyVis *= gbuffer.sunlit * exp(-LEAF_PICTURED * wayOut);
#endif

    // a leaf's own crown dims the light behind it but does not stop it: only what stands beyond does
    vec2 leaf = vec2(0.0);
    float beyond = 1.0;
    if (crown) {
        leaf = leaf_unpack(gbuffer.finish);
        leaf.x *= u_shade.z;
#ifndef VISU_PEOPLE
        if (u_shadow.y > 0.5) {
            vec3 past = s.P + toKey * max(u_shade.w, wayOut * gbuffer.crown);
            int c = csm_pick(past);
            beyond = 1.0 - shadow_sample(shadowmap, past, toKey, toKey, u_light_space[c], c, u_shadow.y > 1.5);
        }
#endif
        beyond *= gbuffer.sunlit;
    }

    if (u_sun_direction.w > 0.0) {
        vec3 L = normalize(-u_sun_direction.xyz);
        vec3 radiance = u_sun_color.rgb * u_sun_direction.w;
        float vis = moonKey ? 1.0 : keyVis;
#ifdef VISU_PEOPLE
        Lo += people_lit(s, L, L, radiance, vis, moonKey ? 1.0 : through);
#else
        Lo += pbr_shade_wrapped(s, L, radiance, wrap) * vis;
#endif
        if (s.sheen > 0.0) {
            Lo += pbr_sheen(s, L, radiance) * vis;
            Lo += s.albedo / PI * radiance * (pbr_cloth_facing(s, L) - max(dot(s.N, L), 0.0)) * vis;
        }
        if (thickness > 0.0) {
            float t = pow(clamp(dot(s.V, -L), 0.0, 1.0), 2.0);
            transmitted = s.albedo * radiance * t * thickness * vis;
        }
        if (crown) {
            transmitted = radiance * leaf_through(s.N, s.V, L, s.albedo, leaf, vis, moonKey ? 1.0 : beyond);
        }
    }

    // zero while the moon is down or new: the same for every pixel
    if (u_moon_direction.w > 0.0) {
        vec3 L = normalize(-u_moon_direction.xyz);
        vec3 radiance = u_moon_color.rgb * u_moon_direction.w;
        float vis = moonKey ? keyVis : 1.0;
#ifdef VISU_PEOPLE
        Lo += people_lit(s, L, L, radiance, vis, moonKey ? through : 1.0);
#else
        Lo += pbr_shade_wrapped(s, L, radiance, wrap) * vis;
#endif
        if (thickness > 0.0) {
            float t = pow(clamp(dot(s.V, -L), 0.0, 1.0), 2.0);
            transmitted += s.albedo * radiance * t * thickness * vis;
        }
        if (crown) {
            transmitted += radiance * leaf_through(s.N, s.V, L, s.albedo, leaf, vis, moonKey ? beyond : 1.0);
        }
    }

    vec3 vsmDebug = vec3(0.0);
    // the pixel's z-bin gives a range of visible lights, its tile a mask over them
    {
        float viewDepth = -(u_view * vec4(s.P, 1.0)).z;
        uvec2 range = light_range(viewDepth, u_cluster_head, u_cluster_z);
        if (range.x <= range.y) {
            vec2 pixel = min(v_uv * u_resolution.xy, u_resolution.xy - vec2(1.0));
            uint base = light_tile_base(pixel, u_cluster_head);
#ifdef VISU_LAMPS
            vec2 shares = lamp_shares(pixel, u_resolution.xy);
            float vis = shares.x;
#else
            // the world size of one screen pixel here, which picks the shadow page level
            float footprint = vsm_footprint(viewDepth, u_projection[1][1], u_resolution.y);
#endif
            for (uint w = range.x >> 5u; w <= (range.y >> 5u); w++) {
                uint bits = light_word(base, w, range);
                while (bits != 0u) {
                    uint b = uint(findLSB(bits));
                    bits &= bits - 1u;
                    uint slot = light_slot(w * 32u + b);
                    LightGpu l = u_lights[slot];
                    vec4 pr = l.position_radius;
                    vec3 toLight = pr.xyz - s.P;
                    float dist = length(toLight);
                    if (dist >= pr.w) {
                        continue;
                    }
                    vec3 Lc = toLight / max(dist, 1e-4);
#ifndef VISU_PEOPLE
                    if (!through_lit && dot(s.N, Lc) <= 0.0 && u_vsm.z < 0.5) {
                        continue;
                    }
#endif
                    vec3 radiance = light_radiance(l, dist, u_cluster_z.w);
#ifdef VISU_SPOTS
                    // outside a spot's cone: no light, so no shadow lookup either
                    float cone = light_cone(l, -Lc);
                    if (cone <= 0.0) {
                        continue;
                    }
                    radiance *= cone;
#endif
                    vec3 Ls = pbr_sphere_l(toLight, s.V, s.N, l.source.x);
#ifndef VISU_LAMPS
                    float vis = 1.0;
                    float fade = vsm_light_fade(l, u_camera_position.xyz, u_vsm);
                    if (fade > 0.0) {
#ifdef VISU_PEOPLE
                        // a hair faces no way: round it across the light
                        vec3 plane = g_person == GBUFFER_ID_HAIR ? Lc : g_faces;
                        float seen = vsm_soft(slot, pr.xyz, pr.w, s.P + g_faces * l.source.z, plane, footprint, u_vsm.y, g_dither);
#else
                        float seen = vsm_lookup(slot, pr.xyz, pr.w, s.P + s.N * l.source.z, footprint, u_vsm.y);
#endif
                        vis = mix(1.0, seen < -0.5 ? 1.0 : seen, fade);
                        // debug view: red has no page, magenta a stale one, green is lit, blue is shadowed
                        if (u_vsm.z > 0.5) {
                            vsmDebug += seen < -1.5 ? vec3(1.0, 0.0, 1.0) : (seen < -0.5 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, seen, 1.0 - seen));
                        }
                    }
#endif
#if !defined(VISU_PEOPLE) && !defined(VISU_LAMPS)
                    if (vis <= 0.0) {
                        continue;
                    }
#endif
#ifdef VISU_PEOPLE
                    // what is all but dark shows no finer shade
                    float beside = vis > 0.04 ? vis * people_contact(Lc, 0.05) : vis;
                    // no map says how thick it is toward a lamp: the painted one has to
                    g_slab = g_through > 0.3 ? mix(9.0, 2.5, g_through) : -1.0;
#ifdef VISU_LAMPS
                    // no traced ray meets a person, so their own shade is all there is of them
                    beside *= people_sees(s.N, Lc);
#endif
                    Lo += people_lit(s, Lc, Ls, radiance, beside, vis);
#elif defined(VISU_LAMPS)
                    Lo += lamp_lit(s, Lc, Ls, radiance, wrap, shares);
#else
                    Lo += pbr_shade_sphere(s, Lc, Ls, radiance, wrap) * vis;
#endif
                    if (thickness > 0.0) {
                        float t = pow(clamp(dot(s.V, -Lc), 0.0, 1.0), 2.0);
                        transmitted += s.albedo * radiance * t * thickness * vis;
                    }
                    // a lamp stands close, so what shades the leaf is as likely a wall as its crown
                    if (crown) {
                        transmitted += radiance * leaf_through(s.N, s.V, Lc, s.albedo, leaf, vis, vis);
                    }
                }
            }
        }
    }

    vec3 ambient = vec3(0.0);
    {
        float NdotV = max(dot(s.N, s.V), 0.0);
        vec3 R = normalize(reflect(-s.V, s.N));

        vec3 F = fresnel_schlick_roughness(s.F0, NdotV, s.roughness);
        vec3 kD = (vec3(1.0) - F) * (1.0 - s.metallic);

        vec3 diffuseIBL = vec3(0.0);
        // the share of the pixel's surroundings that rays know: what stands in for them is left out
        float known = 0.0;
#ifdef VISU_RTGI
        vec4 traced_here = texture(traced_light, v_uv);
        known = traced_here.a;
        vec3 irradiance = traced_here.rgb * PI;
        diffuseIBL = traced_here.rgb * s.albedo;
#elif defined(USE_IBL)
        // lod 0: screen-space derivatives of N across a sphere are
        // meaningless, and a 1-mip cube reads black on iOS at high lod
#ifdef VISU_PEOPLE
        // under a brim the light comes from the ground, under a chin from above
        vec3 from = g_person == GBUFFER_ID_EYE ? g_inner : normalize(s.N + vec3(0.0, g_lean, 0.0));
#else
        vec3 from = s.N;
#endif
        vec3 irradiance = mix(
            textureLod(ibl_irradiance_map, from, 0.0).rgb,
            textureLod(ibl_irradiance_map_b, from, 0.0).rgb,
            u_ibl.z
        );
        diffuseIBL = irradiance * s.albedo / PI;
#else
        diffuseIBL = vec3(0.03) * s.albedo;
#endif

        vec3 specIBL = vec3(0.0);
#ifdef USE_IBL
        float maxLod = max(u_ibl.x - 1.0, 0.0);
        vec3 prefiltered = mix(
            textureLod(ibl_prefilter_map, R, s.roughness * maxLod).rgb,
            textureLod(ibl_prefilter_map_b, R, s.roughness * maxLod).rgb,
            u_ibl.z
        );
        vec2 brdf = texture(ibl_brdf_lut, vec2(NdotV, s.roughness)).rg;
        specIBL = prefiltered * (s.F0 * brdf.x + brdf.y);
#elif defined(USE_ENV_CUBEMAP)
        // y is the env cube mip count; skip the 1x1 lod
        float maxLod = max(u_ibl.y - 2.0, 0.0);
        vec3 env = textureLod(environment_cubemap, R, s.roughness * maxLod).rgb;
        // no split-sum LUT on this path, so Fresnel alone
        specIBL = env * F;
#endif

#ifdef VISU_PEOPLE
        vec3 mirrored = specIBL;
#endif

        // the moonlit and starlit sky the night probes were baked without
        vec3 night = u_night_ambient.rgb * mix(u_night_ambient.w, 1.0, s.N.y * 0.5 + 0.5);
#ifdef VISU_RTGI
        // the traced light has the night in it
        night = vec3(0.0);
#endif
        diffuseIBL += night * s.albedo;

        // the sky is not all a shaded leaf sees: the lit leaves round it pass their light on, which
        // is green and warm where the sky is blue, and they hide most of what it would mirror
        if (gbuffer_id_soft_ao(gbuffer.id)) {
            float day = max(-u_sun_direction.y, 0.0) * u_sun_direction.w;
            float glow = day * gbuffer.sunlit * (1.0 - known);
            if (crown) {
                glow *= leaf_fill(s.N, -normalize(u_sun_direction.xyz), leaf.y, keyVis);
                diffuseIBL *= mix(leaf_sky(s.N, leaf.y), 1.0, known);
                specIBL *= leaf.y;
            }
            diffuseIBL += s.albedo * u_sun_color.rgb * LEAF_GLOW * glow;
            specIBL *= LEAF_MIRROR;
        }

        // inside a building only what comes through its openings is left of the outdoor light
        vec2 openness = mix(vec2(1.0), gbuffer.openness, u_ibl.w);
        openness.x = mix(openness.x, 1.0, known);
        // and it met the walls on its way in: the farther, the less is left of the sky's blue and of the
        // yellow of the ground, which a ceiling would wear pure
        diffuseIBL = mix(
            diffuseIBL,
            s.albedo * dot(diffuseIBL / max(s.albedo, vec3(1e-3)), vec3(0.30, 0.59, 0.11)) * vec3(1.05, 1.0, 0.91),
            0.85 * (1.0 - openness.x)
        );
        vec3 diffuse = kD * diffuseIBL * openness.x;
#ifdef VISU_PEOPLE
        if (g_person == GBUFFER_ID_SKIN) {
            // light that got lost in a fold went through skin, so what comes out of it is red
            // and what comes from below has the chest and the cheeks in its way
            float below = clamp(-s.N.y, 0.0, 1.0);
            // unless the skin knows that by itself
            below *= smoothstep(0.55, 0.95, g_sees);
            diffuse *= mix(vec3(1.0), vec3(0.34, 0.38, 0.42), below * (2.0 - below));
            diffuse *= pow(vec3(g_sees), vec3(0.80, 0.97, 1.0));
            vec3 bare = g_dye / max(s.albedo, vec3(1e-3));
            g_skin += diffuse * pow(vec3(s.ao), vec3(0.62, 0.92, 1.0)) * bare;
            diffuse = vec3(0.0);
            // so does what the ground throws up at a chin, which would be a stain otherwise
            vec3 up = s.emissive * bare;
            // it is dimmed by all the person hides, and little of that hides the ground
            up *= clamp(1.0 - 1.5 * g_lean, 0.5, 1.0 / max(g_sees, 0.3));
            g_skin += mix(vec3(dot(up, vec3(0.30, 0.59, 0.11))), up, 0.3) * s.ao;
            s.emissive = vec3(0.0);
            specIBL *= g_gloss * people_sees(s.N, R);
        } else if (g_person == GBUFFER_ID_HAIR) {
            // the sky glints along a strand from all round it, and gets lost among them
            // and its blue with it, or black hair reads as slate
            specIBL = mix(prefiltered, vec3(dot(prefiltered, vec3(0.30, 0.59, 0.11))) * vec3(1.06, 1.0, 0.93), 0.75) * mix(0.007, 0.019, g_open);
            // what gets in among strands meets many before it comes out: the sky's blue is lost on the way
            diffuse = mix(diffuse, s.albedo * dot(diffuse / max(s.albedo, vec3(1e-3)), vec3(0.30, 0.59, 0.11)), 0.6) * 1.1;
        }
#endif
        specIBL *= openness.y;
#ifdef VISU_PEOPLE
        if (g_person == GBUFFER_ID_CLOTH)
#endif
        specIBL = pbr_dielectric_spec_limit(specIBL, diffuse, s.metallic, s.roughness * (1.0 - s.specular));
        if (u_shade.y > 0.5) {
            // a smooth surface sees one way only, so a crease hides less of it (Lagarde and de
            // Rousiers); divided by the occlusion everything ambient takes below
            float hidden = pow(NdotV + s.ao, exp2(-16.0 * s.roughness - 1.0)) - 1.0 + s.ao;
            specIBL *= clamp(hidden, 0.0, 1.0) / max(s.ao, 1e-3);
        }
#ifdef VISU_PEOPLE
        if (g_person == GBUFFER_ID_EYE) {
            // a mirror sees one way, and most of what the head hides lies elsewhere
            float open = g_mirror * sqrt(g_sees);
            specIBL = mirrored * openness.y * (u_shade.y > 0.5 ? open / max(s.ao, 1e-3) : 1.0);
        }
#endif
#ifdef VISU_RTGI
        // rays know what is near already; the creases they miss are the occlusion's. Everything
        // ambient is multiplied by all of it below
#ifdef VISU_PEOPLE
        // no ray meets a person: what lids and strands keep off is known here alone
        known = g_person == GBUFFER_ID_EYE || g_person == GBUFFER_ID_HAIR ? 0.0 : known;
#endif
        diffuse *= mix(1.0, mix(1.0, s.ao, u_traced.x) / max(s.ao, 1e-3), known);
#endif
        ambient = diffuse + specIBL;
#ifdef USE_IBL
        if (s.sheen > 0.0) {
            float rim = 1.0 - NdotV;
            ambient += pbr_sheen_tint(s) * (irradiance + night) / PI * rim * rim * rim * openness.x;
        }
#endif
    }

    // a crease is dark because the sky cannot reach it, not because a lamp cannot
    vec3 lit = u_shade.x > 0.5 ? Lo + ambient * s.ao : (Lo + ambient) * s.ao;
    vec3 color = lit + transmitted + s.emissive;
    color = fog_apply_rays(color, gbuffer.relative, v_uv);
    // the debug tints are display colours: lift them into the scene so the curve hands them back
    if (u_shadow.z > 0.5 && u_shadow.y > 0.5) {
        int cascade = csm_pick(s.P);
        vec3 tint = vec3(1.0, 0.0, 0.0);
        if (cascade == 1) {
            tint = vec3(0.0, 1.0, 0.0);
        } else if (cascade == 2) {
            tint = vec3(0.0, 0.0, 1.0);
        } else if (cascade == 3) {
            tint = vec3(1.0, 0.0, 1.0);
        } else if (cascade == 4) {
            tint = vec3(0.0, 1.0, 1.0);
        }
        color += display_linear(tint * 0.15);
    }
    if (u_vsm.z > 0.5 && dot(vsmDebug, vsmDebug) > 0.0) {
        color = display_linear(clamp(vsmDebug, 0.0, 1.0));
    }
    fragment_color = vec4(color, 1.0);
#ifdef VISU_PEOPLE
    // `skin show`: 1 the light in the skin alone, 2 its gloss, 3 how much of the key light and the sky arrives
    int show = int(u_sun_color.w * 0.25);
    if (show > 0) {
        fragment_color.rgb = show == 2 ? color : show == 3 ? vec3(keyVis, s.ao, g_sees) : vec3(0.0);
        g_skin *= show == 1 ? 1.0 : 0.0;
    }
    // fog over the sum of both is one fade and one glow; the glow is in `color` already
    vec3 veil = fog_apply_rays(vec3(0.0), gbuffer.relative, v_uv);
    fragment_skin = vec4(max(fog_apply_rays(g_skin, gbuffer.relative, v_uv) - veil, vec3(0.0)), g_person == GBUFFER_ID_SKIN ? 1.0 : 0.0);
#endif
}
