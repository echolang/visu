/**
 * The pixel of a person one looks at (`people_place`) and what stands in the way of a light close to
 * it, looked for on the screen.
 */
#ifndef VISU_PEOPLE_CONTACT_GLSL
#define VISU_PEOPLE_CONTACT_GLSL

#include "visu/screen.glsl"

uint g_person = 0u;
// where the pixel is, from the eye, and which way its skin faces
vec3 g_at = vec3(0.0);
vec3 g_faces = vec3(0.0, 1.0, 0.0);
// pixels a metre fills there
float g_metre = 0.0;
float g_dither = 0.0;
// how much of a difference in place may be no more than rounding
float g_grain = 0.0;

const int CONTACT_STEPS = 14;

void people_place(uint id, vec3 relative, vec3 normal)
{
    g_person = id;
    g_at = relative;
    g_faces = normal;
    g_metre = abs(u_projection[1][1]) * 0.5 * u_resolution.y / max(-(mat3(u_view) * relative).z, 0.05);
    // places are half floats: from two metres on they come in steps of 2 mm, from four in 4 mm, and those
    // steps would show as lines on bare skin, like the grain of wood
    vec3 off = abs(relative);
    g_grain = max(exp2(floor(log2(max(max(off.x, off.y), max(off.z, 0.001)))) - 10.0) - 0.001, 0.0);
    g_dither = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))
        + dot(u_jitter.xy * u_resolution.xy, vec2(3.65, 1.55)));
}

// metres of flesh no light gets through any more
const float SKIN_SLAB_MOST = 0.016;

// how much light comes through skin with this finish
float people_through(float finish)
{
    return clamp((1.0 - finish) / 0.49, 0.0, 1.0);
}

/**
 * What stands in the way of a light within a hand's breadth: hair over a brow, a nose beside its
 * cheek, a collar on a neck, a waistcoat's edge on the shirt, a sleeve beside a chest. Shadow maps
 * of lamps keep centimetres off whatever casts, and without this hair floats before the face and clothes look
 * painted on. Looked for on the screen, along the way to the light, closest together at the start; a
 * hair stops some of it, so many together make a soft shade. `reach` is in metres.
 */
float people_contact(vec3 L, float reach)
{
    if (g_person == GBUFFER_ID_HAIR || g_person == GBUFFER_ID_EYE || g_metre * reach < 6.0 || dot(g_faces, L) <= 0.0) {
        return 1.0;
    }

    vec3 start = g_at + g_faces * 0.0010;
    float open = 1.0;
    for (int i = 0; i < CONTACT_STEPS; i++) {
        float k = (float(i) + g_dither) / float(CONTACT_STEPS);
        float t = reach * k * k + 0.0006;
        vec3 at = start + L * t;
        vec4 clip = u_projection_view * vec4(at + u_camera_position.xyz, 1.0);
        vec2 uv = uv_from_ndc(clip.xy / clip.w);
        if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
            break;
        }
        vec4 there = textureLod(gbuffer_position, uv, 0.0);
        if (there.a < 0.5) {
            continue;
        }
        float gap = length(at) - length(there.xyz) - g_grain;
        bool hair = gbuffer_id_decode(textureLod(gbuffer_id, uv, 0.0).r) == GBUFFER_ID_HAIR;
        // how thick what one sees there may be: nobody knows, a lock is thinner than a nose, and the
        // farther off it stands the likelier it is an arm
        float deep = (hair ? 0.022 : 0.016) + t * 0.45;
        float hit = smoothstep(0.0004 + t * 0.04, 0.0012 + t * 0.10, gap) * (1.0 - smoothstep(deep * 0.6, deep, gap));
        // whole as far as the shadow maps are blind, then handed over to them
        open *= 1.0 - hit * (hair ? 0.42 : 0.72) * (1.0 - smoothstep(0.55, 1.0, k));
    }
    float near = clamp((g_metre * reach - 6.0) / 12.0, 0.0, 1.0);
    return mix(1.0, open, near);
}

#endif
