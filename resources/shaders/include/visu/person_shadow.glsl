/**
 * The key light's shadow maps of the people near the eye (visu::graphics::PersonShadows): one a
 * person, fitted round them, so a texel is a millimetre or two and a collar shades its neck. The
 * includer names PERSON_SHADOW_UNIFORM_SLOT and PERSON_SHADOW_MAP_SLOT.
 */
#ifndef VISU_PERSON_SHADOW_GLSL
#define VISU_PERSON_SHADOW_GLSL

// visu::graphics::PERSON_SHADOW_TILES and PERSON_SHADOW_FRONT
#define PERSON_SHADOW_TILES 5
const float PERSON_SHADOW_FRONT = 6.0;

struct PersonTile {
    // xyz the body's middle from the eye, w metres from where the depth starts to there
    vec4 centre;
    // the map's axes, w one over its half width and half height in metres
    vec4 across;
    vec4 up;
    // xyz the way the light travels, w the metres the depth spans
    vec4 along;
    // xy the tile's middle, zw its half size, in the layer's uv
    vec4 rect;
};

layout(std140, set = 0, binding = PERSON_SHADOW_UNIFORM_SLOT) uniform PersonShadowUniforms {
    // x tiles in use, y texels a layer's side has, z the tangent of the light's angular radius
    vec4 u_person_head;
    PersonTile u_person[PERSON_SHADOW_TILES];
};

// the nearest person's layer, then the one the others share
layout(set = 1, binding = PERSON_SHADOW_MAP_SLOT) uniform sampler2DArray person_shadow_map;

/**
 * Metres between `at` (from the body's middle), moved `shift` metres across the map, and what stands
 * nearest the light before it; -1 with nothing there. A place behind the map's far end counts too.
 */
float person_gap(int i, vec3 at, vec2 shift)
{
    PersonTile t = u_person[i];
    vec2 q = (vec2(dot(t.across.xyz, at), dot(t.up.xyz, at)) + shift) * vec2(t.across.w, t.up.w);
    if (any(greaterThan(abs(q), vec2(0.995)))) {
        return -1.0;
    }

    vec2 uv = t.rect.xy + vec2(q.x, -q.y) * t.rect.zw;
    float depth = textureLod(person_shadow_map, vec3(uv, i == 0 ? 0.0 : 1.0), 0.0).r;
    if (depth >= 1.0) {
        return -1.0;
    }
    return dot(t.along.xyz, at) + t.centre.w - depth * t.along.w;
}

// metres a texel of tile `i` covers, along its longer side
float person_texel(int i)
{
    PersonTile t = u_person[i];
    return max(1.0 / (t.across.w * t.rect.z), 1.0 / (t.up.w * t.rect.w)) / u_person_head.y;
}

// off its surface by what the surface climbs between two taps
vec3 person_off(int i, vec3 normal)
{
    float facing = clamp(-dot(normal, u_person[i].along.xyz), 0.0, 1.0);
    return normal * (person_texel(i) * (0.5 + 2.0 * sqrt(1.0 - facing * facing)));
}

/**
 * The share of the key light that reaches `relative` (from the eye) past everybody with a map:
 * sharp close to what casts, softer the farther off it stands. What casts from nearer than `least`
 * metres is the surface itself; `soft` is the narrowest edge, in metres; `noise` turns the taps.
 */
float person_open(vec3 relative, vec3 normal, float least, float soft, float noise)
{
    float open = 1.0;
    int count = int(u_person_head.x);
    for (int i = 0; i < count; i++) {
        vec3 at = relative - u_person[i].centre.xyz + person_off(i, normal);
        float gap = 0.0;
        float hits = 0.0;
        for (int k = 0; k < 5; k++) {
            float a = (float(k) + noise) * 2.39996323;
            float g = person_gap(i, at, vec2(cos(a), sin(a)) * sqrt((float(k) + 0.5) / 5.0) * max(soft, 0.005));
            if (g > least) {
                gap += g;
                hits += 1.0;
            }
        }
        if (hits == 0.0) {
            continue;
        }

        float wide = clamp(gap / hits * u_person_head.z, max(soft, person_texel(i) * 1.5), 0.03);
        float shut = 0.0;
        for (int k = 0; k < 10; k++) {
            float a = (float(k) + noise) * 2.39996323 + noise * 6.2831853;
            // over a ramp: what stands just about `least` off would come and go from pixel to pixel
            shut += 0.1 * smoothstep(least * 0.8, least * 1.5, person_gap(i, at, vec2(cos(a), sin(a)) * sqrt((float(k) + 0.5) / 10.0) * wide));
        }
        open = min(open, 1.0 - shut);
    }
    return open;
}

/**
 * Metres of flesh between `relative` and where the key light went in, the mean of what lies there; -1
 * on nobody with a map, or where the light meets this very side.
 */
float person_flesh(vec3 relative, float noise)
{
    int count = int(u_person_head.x);
    for (int i = 0; i < count; i++) {
        vec3 at = relative - u_person[i].centre.xyz;
        float sum = 0.0;
        float hits = 0.0;
        for (int k = 0; k < 6; k++) {
            float a = (float(k) + noise) * 2.39996323;
            // light spreads in there, so an edge of what it went in by is never seen sharp
            float gap = person_gap(i, at, vec2(cos(a), sin(a)) * sqrt((float(k) + noise) / 6.0) * 0.0022);
            if (gap > 0.0004) {
                sum += gap;
                hits += 1.0;
            }
        }
        if (hits > 0.0) {
            return sum / hits;
        }
    }
    return -1.0;
}

/**
 * One ray from `relative` to the point `disk` (in radii) of the light's disk: metres to the nearest
 * person in its way, -1 when there is none.
 */
float person_hit(vec3 relative, vec3 normal, vec2 disk)
{
    float hit = -1.0;
    int count = int(u_person_head.x);
    for (int i = 0; i < count; i++) {
        vec3 at = relative - u_person[i].centre.xyz + person_off(i, normal);
        float gap = person_gap(i, at, disk * (u_person_head.z * max(dot(u_person[i].along.xyz, at), 0.0)));
        if (gap > 0.004 && (hit < 0.0 || gap < hit)) {
            hit = gap;
        }
    }
    return hit;
}

/**
 * Metres toward the light at which `relative` has left the body it is on, 0 on nobody with a map.
 */
float person_exit(vec3 relative)
{
    float exit = 0.0;
    int count = int(u_person_head.x);
    for (int i = 0; i < count; i++) {
        PersonTile t = u_person[i];
        vec3 at = relative - t.centre.xyz;
        vec2 q = vec2(dot(t.across.xyz, at) * t.across.w, dot(t.up.xyz, at) * t.up.w);
        float deep = t.centre.w - PERSON_SHADOW_FRONT;
        float along = dot(t.along.xyz, at);
        if (all(lessThan(abs(q), vec2(1.0))) && abs(along) < deep) {
            exit = max(exit, along + deep);
        }
    }
    return exit;
}

#endif
