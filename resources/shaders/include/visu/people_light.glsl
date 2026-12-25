/**
 * How the light pass's people variants light skin, hair and eyes (visu/people_surface.glsl wrote
 * them). Skin sends its diffuse light to `g_skin` instead of returning it, over the square root of
 * its albedo: people_scatter.frag blurs it as light spreads under skin and takes the other root.
 */
#ifndef VISU_PEOPLE_LIGHT_GLSL
#define VISU_PEOPLE_LIGHT_GLSL

#include "visu/people_surface.glsl"
#include "visu/people_contact.glsl"

vec3 g_skin = vec3(0.0);
// how much light comes through this skin
float g_through = 0.0;
vec3 g_strand = vec3(0.0);
// how far this strand's scales tip its glint along it
float g_tip = 0.0;
// 1 for a strand on top, 0 for one deep among the others
float g_open = 1.0;
// what the lids leave of the light on this place of the eyeball
float g_lids = 1.0;

const int FOLD_TAPS = 8;

// how far past the edge of the light rough cloth is still lit, as a share of facing it
const float CLOTH_WRAP = 0.3;

/**
 * The share of the sky that is left in the small folds of a face, at the root of hair and under it.
 */
float people_fold(vec2 uv)
{
    // cloth folds wider than a face
    float REACH = g_person == GBUFFER_ID_CLOTH ? 0.035 : 0.013;
    if (g_metre * REACH < 4.0) {
        return 1.0;
    }

    vec2 step_ = g_metre * REACH / u_resolution.xy;
    float shut = 0.0;
    for (int i = 0; i < FOLD_TAPS; i++) {
        float a = (float(i) + g_dither) * 2.39996323 + g_dither * 6.2831853;
        float r = sqrt((float(i) + 0.5) / float(FOLD_TAPS));
        vec4 there = textureLod(gbuffer_position, uv + vec2(cos(a), sin(a)) * r * step_, 0.0);
        vec3 to = there.xyz - g_at;
        float far = length(to);
        shut += there.a * max((dot(to, g_faces) - g_grain) / max(far, 1e-4) - 0.12, 0.0) * (1.0 - smoothstep(REACH, REACH * 2.2, far));
    }
    return clamp(1.0 - shut / float(FOLD_TAPS) * 1.7, 0.15, 1.0);
}

/**
 * The lids over an eyeball, looked for on the screen, so they shade it however they are shaped and
 * wherever the eye looks: how much of the light they take, and the line of tears where the lower
 * one meets the ball, which stands up and mirrors the sky.
 */
void people_lids(vec2 uv, vec3 relative, inout PBRSurface s)
{
    float depth = max(-(mat3(u_view) * relative).z, 0.05);
    vec2 metre = vec2(u_projection[0][0], abs(u_projection[1][1])) * 0.5 / depth;
    // from afar an eye is a few pixels, and those see too little
    float near = clamp(metre.y * u_resolution.y * 0.0012 - 0.4, 0.0, 1.0);
    if (near <= 0.0) {
        g_lids = 0.6;
        s.ao *= 0.6;
        return;
    }

    float turn = 6.2831853 * fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    float cover = 0.0;
    float total = 0.0;
    float tears = 0.0;
    for (int i = 0; i < 16; i++) {
        float a = float(i) * 2.39996323 + turn;
        float r = i < 5 ? 0.0007 : 0.0055 * sqrt((float(i) - 4.0) / 12.0);
        vec2 at = uv + vec2(cos(a), sin(a)) * r * metre;
        uint id = gbuffer_id_decode(textureLod(gbuffer_id, at, 0.0).r);
        float lid = id == GBUFFER_ID_SKIN ? 1.0 : id == GBUFFER_ID_HAIR ? 0.5 : 0.0;
        // light comes from above, so the upper lid takes more of it
        float above = (textureLod(gbuffer_position, at, 0.0).xyz - relative).y;
        if (i < 5) {
            tears += above < 0.0 && lid > 0.75 ? 0.5 : 0.0;
        } else {
            float w = above > 0.0 ? 1.5 : 0.6;
            cover += lid * w;
            total += w;
        }
    }

    g_lids = mix(0.6, 1.0 - 0.75 * smoothstep(0.05, 0.75, cover / total), near);
    s.ao *= g_lids;
    // blood in the lids colours what light gets in under them
    s.albedo *= mix(vec3(0.92, 0.66, 0.58), vec3(1.0), smoothstep(0.25, 1.0, g_lids));
    tears = min(tears, 1.0) * near;
    s.N = normalize(mix(s.N, normalize(s.V + vec3(0.0, 0.9, 0.0)), tears * 0.45));
    s.F0 = mix(s.F0, vec3(0.035), tears);
}

void people_begin(GBuffer g, inout PBRSurface s)
{
    people_place(g.id, g.relative, s.N);
    if (g.id == GBUFFER_ID_SKIN) {
        g_through = people_through(g.finish);
        s.F0 = vec3(0.028);
        s.specular = 1.0;
        s.ao *= people_fold(v_uv);
    } else if (g.id == GBUFFER_ID_HAIR) {
        s.albedo *= s.albedo;
        vec3 a, b;
        people_frame(s.N, a, b);
        float turn = (g.metallic - 0.5) * 6.2831853;
        g_strand = a * cos(turn) + b * sin(turn);
        g_tip = (g.finish - 0.5) * 0.30;
        // strands lie in each other's way, but none is ever quite out of the light
        g_open = 0.15 + 0.85 * clamp((1.0 - g.roughness) / HAIR_OPEN, 0.0, 1.0);
        s.metallic = 0.0;
        s.F0 = vec3(0.046);
        // the finish byte is the strand's own number here: read as cloth, every other strand shone like linen
        s.specular = 0.0;
        s.sheen = 0.0;
    } else if (g.id == GBUFFER_ID_CLOTH) {
        s.ao *= mix(1.0, people_fold(v_uv), 0.8);
    } else {
        s.F0 = vec3(0.025);
        s.specular = 1.0;
        people_lids(v_uv, g.relative, s);
    }
}

float people_lobe(float width, float x)
{
    return exp(-0.5 * x * x / (width * width)) / (2.5066283 * width);
}

/**
 * One light on a strand: the glint off its surface, the light that passes through it, the glint
 * from its far side in its own colour, and what bounces about among the strands (after Marschner
 * and Karis).
 */
vec3 people_hair_lit(vec3 T, vec3 N, vec3 V, vec3 L, vec3 color, float vis)
{
    // a strand in deep shade is stored as black, and black to the power of nothing is no number
    color = max(color, vec3(0.002));
    float sinL = clamp(dot(T, L), -1.0, 1.0);
    float sinV = clamp(dot(T, V), -1.0, 1.0);
    float VoL = dot(V, L);
    float cosD = clamp(cos(0.5 * abs(asin(sinV) - asin(sinL))), 0.05, 0.9999);
    vec3 Lp = L - sinL * T;
    vec3 Vp = V - sinV * T;
    float cosPhi = dot(Lp, Vp) * inversesqrt(dot(Lp, Lp) * dot(Vp, Vp) + 1e-4);
    float cosHalf = sqrt(clamp(0.5 + 0.5 * cosPhi, 0.0, 1.0));
    float across = sinL + sinV + g_tip;

    float fresnel = 0.046 + 0.5 * pow(1.0 - sqrt(clamp(0.5 + 0.5 * VoL, 0.0, 1.0)), 5.0);
    // what glints is never one clean surface, so a little of the hair's own hue is in it
    vec3 hue = clamp(color / max(dot(color, vec3(0.3, 0.59, 0.11)), 1e-3), 0.0, 2.5);
    vec3 glint = mix(vec3(1.0), hue, 0.55) * (people_lobe(0.17, across + 0.07) * 0.72 * cosHalf * fresnel);

    float ior = 1.19 / cosD + 0.36 * cosD;
    float h = (1.0 + (0.6 - 0.8 * cosPhi) / ior) * cosHalf;
    float f = 0.046 + 0.954 * pow(1.0 - cosD * sqrt(clamp(1.0 - h * h, 0.0, 1.0)), 5.0);
    // one strand lets black through as grey, but light meets several: against the sun a black beard was frosted
    vec3 passed = pow(color, vec3(max(0.5 * sqrt(max(1.0 - (h / ior) * (h / ior), 0.0)) / cosD, 0.65)));
    vec3 through = people_lobe(0.12, across - 0.035) * (1.0 - f) * (1.0 - f) * passed * exp(-3.65 * cosPhi - 3.98);

    float f2 = 0.046 + 0.954 * pow(1.0 - cosD * 0.5, 5.0);
    vec3 back = people_lobe(0.34, across - 0.12) * (1.0 - f2) * (1.0 - f2) * f2 * pow(color, vec3(0.8 / cosD)) * exp(17.0 * cosPhi - 16.78);

    // the mass of it: a surface that wraps, the farther in the more its own colour
    // looking straight along the strand, or from behind it, leaves no direction to normalise
    vec3 toward = Vp * inversesqrt(dot(Vp, Vp) + 1e-6);
    vec3 facing = mix(toward, N, 0.65);
    facing *= inversesqrt(dot(facing, facing) + 1e-6);
    float wrap = clamp((dot(facing, L) + 0.45) / 2.1, 0.0, 1.0);
    float luma = max(dot(color, vec3(0.3, 0.59, 0.11)), 1e-3);
    // less than the root of the colour, or black hair comes out grey
    vec3 mass = pow(max(color, vec3(0.0)), vec3(0.8)) * 1.25 * wrap / PI * pow(clamp(color / luma, 0.0, 4.0), vec3(1.0 - vis)) * 0.55;

    // strands on the side away from the light do not glint
    float faces = clamp(dot(N, L) * 1.4 + 0.45, 0.0, 1.0);
    return ((glint + back) * faces + through) * g_open * vis + mass * vis;
}

/**
 * The diffuse and the highlight of one light. `S` is the highlight's own direction (a lamp has a
 * size), `beyond` the share of it that reaches the far side of thin skin.
 */
vec3 people_lit(PBRSurface s, vec3 L, vec3 S, vec3 radiance, float vis, float beyond)
{
    if (g_person == GBUFFER_ID_HAIR) {
        return people_hair_lit(g_strand, s.N, s.V, L, s.albedo, vis) * radiance;
    }

    float NdotL = dot(s.N, L);
    // light goes a little way through rough cloth and comes out beside: without that every thread is
    // either lit or not where the sun only grazes it, and the weave stands there as dirt
    if (g_person == GBUFFER_ID_CLOTH) {
        float wide = CLOTH_WRAP * smoothstep(0.45, 0.75, s.roughness) * (1.0 - s.metallic);
        float soft = max(NdotL + wide, 0.0) / ((1.0 + wide) * (1.0 + wide)) - max(NdotL, 0.0);
        return (pbr_shade_sphere(s, L, S, radiance, 0.0) + s.albedo / PI * radiance * soft) * vis;
    }

    float lit = max(NdotL, 0.0);
    vec3 H = normalize(s.V + S);
    vec3 F;
    if (g_person == GBUFFER_ID_SKIN) {
        vec3 sharp = pbr_specular(s.N, s.V, H, S, s.F0, s.roughness * 0.72, F);
        vec3 broad = pbr_specular(s.N, s.V, H, S, s.F0, min(s.roughness * 1.35, 1.0), F);
        vec3 root = sqrt(s.albedo);
        g_skin += root * radiance * lit * vis / PI;
        // through an ear or a nostril the light comes out red
        float turned = clamp(0.35 - NdotL * 0.9, 0.0, 1.0);
        g_skin += root * vec3(1.0, 0.20, 0.09) * radiance * turned * g_through * g_through * beyond * 0.16 / PI;
        // the down on a cheek catches the light where one looks along it
        float edge = 1.0 - max(dot(s.N, s.V), 0.0);
        g_skin += root * radiance * vis * edge * edge * edge * edge * max((NdotL + 0.4) / 1.4, 0.0) * 0.07;
        return mix(broad, sharp, 0.35) * radiance * lit * vis;
    }

    vec3 spec = pbr_specular(s.N, s.V, H, S, s.F0, s.roughness, F);
    // the ball is soft inside: light wraps a little
    float soft = max((NdotL + 0.25) / 1.25, 0.0);
    return (s.albedo / PI * soft + spec * lit) * radiance * vis * g_lids;
}

#endif
