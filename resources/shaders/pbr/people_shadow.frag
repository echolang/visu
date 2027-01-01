#version 450

#pragma visu variant rtshadow VISU_RTSHADOW=1

// visu::graphics::PeopleShadowPass: how much of the key light arrives on people. What stands off
// them (trees, walls, hills) comes from the cascades or the traced shadow, what they wear and who
// stands beside them from their own maps, and what those are too coarse for from the screen.
layout(location = 0) in vec2 v_uv;
// r on this side, g on the far side of thin skin, b how thin it is there: 1 nothing, 0 too thick
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"
#include "visu/gbuffer_id.glsl"

layout(std140, set = 0, binding = 0) uniform PeopleShadowUniforms {
    mat4 u_light_space[5];
    vec4 u_splits;
    // xyz toward the key light, w 1 when the cascades' edges are smooth
    vec4 u_key;
};

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_normal;
layout(set = 1, binding = 2) uniform sampler2D gbuffer_material;
layout(set = 1, binding = 3) uniform sampler2D gbuffer_id;
layout(set = 1, binding = 4) uniform sampler2DArray shadowmap;
#ifdef VISU_RTSHADOW
layout(set = 1, binding = 6) uniform sampler2D rtshadow;
#endif

#define PERSON_SHADOW_UNIFORM_SLOT 2
#define PERSON_SHADOW_MAP_SLOT 5
#include "visu/person_shadow.glsl"
#include "visu/people_contact.glsl"
#include "visu/shadow.glsl"

// how near something has to be to be the surface itself: skin and cloth lie millimetres apart, hair
// is a heap of cards and shades itself softly
const float SELF = 0.0035;
const float SELF_HAIR = 0.012;
// cloth is drawn with triangles a finger wide: they step out of its smooth normal by more, and what is
// thinner than that (a collar, a pocket) `people_contact` finds on the screen
const float SELF_CLOTH = 0.010;
const float SOFT = 0.0012;
const float SOFT_CLOTH = 0.006;
const float SOFT_HAIR = 0.007;
// a surface that barely faces the light is where its triangles and its smooth normal disagree most:
// there the edge is this much wider, and what stands this much farther off still counts as itself
const float GRAZING_SOFT = 0.012;
const float GRAZING_SELF = 0.030;
// fibres catch light a little past the edge of the lit side, so cloth is asked there too
const float CLOTH_ROUND = -0.5;

// a texel here is as wide as a hand, and its steps show on a body: four looks, turned from pixel to
// pixel, make one soft edge of them
float cascades(vec3 world, vec3 normal)
{
    int c = csm_index((u_view * vec4(world, 1.0)).z, u_splits);
    mat4 space = u_light_space[c];
    float texel = 2.0 / (length(vec3(space[0][0], space[1][0], space[2][0])) * float(textureSize(shadowmap, 0).x));
    vec3 side = normalize(cross(u_key.xyz, abs(u_key.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
    vec3 over = cross(u_key.xyz, side);
    float shut = 0.0;
    for (int i = 0; i < 4; i++) {
        float a = (float(i) + g_dither) * 1.5707963;
        float r = texel * 1.4 * sqrt((float(i) + 0.5) / 4.0);
        shut += shadow_sample(shadowmap, world + (side * cos(a) + over * sin(a)) * r, normal, u_key.xyz, space, c, u_key.w > 0.5);
    }
    return 1.0 - shut * 0.25;
}

/**
 * `relative` without the steps of its half floats: which way it lies is known from the pixel, and how far off
 * is spread over the step it was rounded by. As it was stored, an edge of shadow that grazes cloth has teeth.
 */
vec3 unstepped(vec3 relative)
{
    vec4 far = u_inverse_projection * vec4(ndc_from_uv(v_uv), 1.0, 1.0);
    vec3 way = normalize(transpose(mat3(u_view)) * (far.xyz / far.w));
    vec3 off = abs(relative);
    float rounded = exp2(floor(log2(max(max(off.x, off.y), max(off.z, 0.001)))) - 10.0);
    return way * (dot(relative, way) + (g_dither - 0.5) * rounded);
}

void main()
{
    uint id = gbuffer_id_decode(texture(gbuffer_id, v_uv).r);
    if (id < GBUFFER_ID_SKIN || id > GBUFFER_ID_CLOTH) {
        discard;
    }

    vec3 relative = texture(gbuffer_position, v_uv).xyz;
    vec3 normal = normalize(texture(gbuffer_normal, v_uv).xyz);
    vec3 L = u_key.xyz;
    people_place(id, relative, normal);
    relative = unstepped(relative);
    g_at = relative;
    bool hair = id == GBUFFER_ID_HAIR;

    // past their own body, or the cascades would lay a coarse copy of the shadow under the fine one
    float exit = person_exit(relative);
    vec3 world = relative + u_camera_position.xyz;
    float open = 1.0;
#ifdef VISU_RTSHADOW
    vec2 traced = texture(rtshadow, v_uv).rg;
    if (traced.y < 1.0) {
#endif
        open = exit > 0.0 ? cascades(world + L * (exit + 0.05), L) : cascades(world, normal);
#ifdef VISU_RTSHADOW
    }
    open = mix(open, traced.x, traced.y);
#endif

    float through = open;
    float thin = 0.0;
    if (open > 0.0) {
        float facing = dot(normal, L);
        // hair takes light on every side, a surface turned away takes none whatever stands before it
        if (hair || facing > (id == GBUFFER_ID_CLOTH ? CLOTH_ROUND : 0.0)) {
            float graze = hair ? 0.0 : 1.0 - smoothstep(0.0, 0.45, facing);
            bool cloth = id == GBUFFER_ID_CLOTH;
            float least = (hair ? SELF_HAIR : cloth ? SELF_CLOTH : SELF) + GRAZING_SELF * graze + g_grain;
            float soft = (hair ? SOFT_HAIR : cloth ? SOFT_CLOTH : SOFT) + GRAZING_SOFT * graze;
            open *= person_open(relative, normal, least, soft, g_dither);
            open *= open > 0.0 ? people_contact(L, 0.02) : 1.0;
        } else if (id == GBUFFER_ID_CLOTH) {
            // its own body stands before it, or an edge shows where the asking begins
            open = 0.0;
        }
        if (id == GBUFFER_ID_SKIN && facing < 0.1) {
            float flesh = person_flesh(relative, g_dither);
            if (flesh > 0.0 && flesh < SKIN_SLAB_MOST) {
                thin = 1.0 - sqrt(flesh / SKIN_SLAB_MOST);
                through *= person_open(relative, L, SKIN_SLAB_MOST * 1.2, SOFT, g_dither);
            }
        }
    }

    fragment_color = vec4(open, through, thin, 1.0);
}
