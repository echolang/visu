#version 450
#extension GL_EXT_nonuniform_qualifier : require

// a material with a height map and relief marches it: parallax occlusion on every map sample
#pragma visu variant parallax MODEL_PARALLAX=1
#pragma visu variant skinned_parallax SKINNED=1 MODEL_PARALLAX=1
// the cut-out classes' depth pre-pass: the same vertex program, only the cutout here, so the
// shading pass after it (depth equal, no write) shades each pixel once however deep the foliage
#pragma visu variant prepass PREPASS=1
#pragma visu variant skinned_prepass SKINNED=1 PREPASS=1
// TAA's G-buffer: the same draws, plus each vertex's place last frame for the velocity
// attachment (VISU_GBUFFER_MOTION). The plain programs stay the frame without it, bit for bit
#pragma visu variant motion VISU_GBUFFER_MOTION=1
#pragma visu variant skinned_motion SKINNED=1 VISU_GBUFFER_MOTION=1
#pragma visu variant parallax_motion MODEL_PARALLAX=1 VISU_GBUFFER_MOTION=1
#pragma visu variant skinned_parallax_motion SKINNED=1 MODEL_PARALLAX=1 VISU_GBUFFER_MOTION=1
#pragma visu variant prepass_motion PREPASS=1 VISU_GBUFFER_MOTION=1
#pragma visu variant skinned_prepass_motion SKINNED=1 PREPASS=1 VISU_GBUFFER_MOTION=1
// glass: reflects its surroundings and blurs what is behind it when it is rough
// (visu::graphics::Glazing)
#pragma visu variant pane PANE=1
#pragma visu variant skinned_pane SKINNED=1 PANE=1
// where that glass is and which way it faces, for the rays off it, and the same glass showing what
// they found (visu::graphics::GlassRays)
#pragma visu variant paneform PANE=1 PANE_FORM=1
#pragma visu variant skinned_paneform SKINNED=1 PANE=1 PANE_FORM=1
#pragma visu variant pane_traced PANE=1 PANE_TRACED=1
#pragma visu variant skinned_pane_traced SKINNED=1 PANE=1 PANE_TRACED=1

// pbr/model.frag for the GPU-driven G-buffer draw: the material is the table row the meshlet
// names, its maps are TextureTable slots, so one draw covers every material of a class
layout(location = 0) in vec3 v_position;
layout(location = 1) in vec3 v_normal;
layout(location = 2) in vec4 v_tangent;
layout(location = 3) in vec2 v_uv;
layout(location = 4) in vec4 v_tint;
layout(location = 5) flat in uint v_material;

#include "visu/bindless.glsl"
#include "visu/material_table.glsl"
#ifdef PANE
#include "visu/camera.glsl"
#ifndef SKINNED
#include "visu/surface.glsl"
layout(location = 7) in vec3 v_surface;
layout(location = 8) flat in uint v_seed;
#endif
#ifdef PANE_FORM
#include "visu/pane_wave.glsl"
#include "visu/octahedron.glsl"
#else
#include "visu/pane.glsl"
#endif
layout(location = 0) out vec4 color;

void main()
{
    ModelMaterial mat = materials[v_material];
    vec2 uv = v_uv * mat.uv_scale.xy;
    int flags = int(mat.factors.z + 0.5);
#ifndef PANE_FORM
    vec4 film = vec4(mat.base_color.rgb, 1.0);
    if ((flags & MODEL_MAP_ALBEDO) != 0) {
        film = table_sample(mat.maps0.x, MODEL_TABLE_SAMPLER, uv);
    }
    if ((flags & MODEL_MAP_ALPHA) != 0) {
        film.a = table_sample(mat.maps1.y, MODEL_TABLE_SAMPLER, uv).r;
    }
    film.rgb *= v_tint.rgb;
    film.a *= mat.emissive.a;
#endif
    float roughness = mat.factors.x;
    if ((flags & MODEL_MAP_ROUGHNESS) != 0) {
        roughness = table_sample(mat.maps0.z, MODEL_TABLE_SAMPLER, uv).r;
    }

    vec3 N = normalize(v_normal);
    if (!gl_FrontFacing) {
        N = -N;
    }
#ifndef SKINNED
    N = pane_wave(N, v_surface, v_seed);
#endif

#ifdef PANE_FORM
    color = vec4(octahedron(N), roughness, distance(v_position, u_camera_position.xyz));
#else
    float glow = (flags & MODEL_DUSK_EMISSION) != 0 ? u_sun_color.w : 1.0;
    color = pane_shade(v_position, N, film, mat.emissive.rgb * glow, roughness);
#endif
}
#else
#include "visu/gbuffer_layout.glsl"
#include "visu/leaf.glsl"

#ifdef VISU_GBUFFER_MOTION
layout(location = 6) in vec3 v_previous;
#endif

#if defined(SKINNED) && !defined(PREPASS)
layout(location = 9) in vec4 v_push;
layout(location = 10) in vec3 v_from_eye;
layout(location = 7) in vec4 v_shade;
#endif

#if !defined(SKINNED) && !defined(PREPASS)
#include "visu/surface.glsl"
layout(location = 7) in vec3 v_surface;
layout(location = 8) flat in uint v_seed;
layout(location = 9) flat in uint v_wear;
#endif

#ifdef MODEL_PARALLAX
#include "visu/camera.glsl"

#include "visu/parallax.glsl"
#include "visu/parallax_light.glsl"

// the height map's slot, where on it this pixel is, and tiles from its lowest to its highest
uint g_height;
vec2 g_uv;
float g_lod;
float g_depth;
// the height that lies on the mesh
float g_middle;
// the marched uv jumps from stone to stone: every map is read with the derivatives it had before
vec2 g_dx;
vec2 g_dy;

float map_height(vec2 off)
{
    return (table_sample_lod(g_height, MODEL_TABLE_SAMPLER, g_uv + off, g_lod).r - g_middle) * g_depth;
}

#define PARALLAX_HEIGHT map_height
#define PARALLAX_MARCH map_march
#include "visu/parallax_march.glsl"

#define MAP_SAMPLE(slot, uv) table_sample_grad(slot, MODEL_TABLE_SAMPLER, uv, g_dx, g_dy)
#else
#define MAP_SAMPLE(slot, uv) table_sample(slot, MODEL_TABLE_SAMPLER, uv)
#endif

#ifdef PREPASS
#include "visu/scene_lod.glsl"
#ifndef SKINNED
#include "visu/camera.glsl"
#include "visu/dissolve.glsl"

// metres a leaf card is looked at closely enough to tell it is flat, and how squarely it has to
// face the eye to stand whole (the sine of the angle to its plane)
const vec2 CARD_NEAR = vec2(16.0, 24.0);
const vec2 CARD_EDGE = vec2(0.22, 0.40);
// patches of a picture that go at once, along each side: about a leaf
const float CARD_PATCHES = 72.0;

// a card seen along its edge is a string of squashed leaves: it sheds them as it turns away. Only
// here: what this pass leaves out has no depth for the shading pass to meet
bool card_edge_on()
{
    vec3 to_eye = u_camera_position.xyz - v_position;
    float away = length(to_eye);
    vec3 plane = cross(dFdx(v_position), dFdy(v_position));
    float facing = abs(dot(plane, to_eye)) / max(length(plane) * away, 1e-12);
    float whole = max(smoothstep(CARD_EDGE.x, CARD_EDGE.y, facing), smoothstep(CARD_NEAR.x, CARD_NEAR.y, away * camera_lens()));
    vec2 leaf = floor(v_uv * vec2(CARD_PATCHES, CARD_PATCHES * 0.5));
    return fract(52.9829189 * fract(dot(leaf, vec2(0.06711056, 0.00583715)))) >= whole;
}
#endif

void main()
{
    ModelMaterial mat = materials[v_material & SCENE_MATERIAL_MASK];
#ifndef SKINNED
    // before any discard: it takes derivatives
    bool edge = card_edge_on() && (int(mat.factors.z + 0.5) & MODEL_LEAF) != 0;
    edge = edge || dissolve_drops(v_material >> SCENE_FADE_MATERIAL_SHIFT, gl_FragCoord.xy);
#else
    bool edge = false;
#endif
    if (table_alpha_cutout(mat, v_uv) || edge) {
        discard;
    }
}
#else
#ifndef SKINNED
#include "visu/camera.glsl"
#include "visu/normal_map.glsl"
#include "visu/grain.glsl"
#include "visu/wear.glsl"
#else
#include "visu/people_surface.glsl"
#include "visu/eye.glsl"
#include "visu/self_shade.glsl"
#include "visu/cloth.glsl"
#endif

void main()
{
    ModelMaterial mat = materials[v_material];
    vec2 uv = v_uv * mat.uv_scale.xy;
#ifndef SKINNED
    if (mat.surface.x > 0.0) {
        uv += surface_crop(v_seed);
    }
#endif
    int flags = int(mat.factors.z + 0.5);

    // a leaf card's normal is its crown's and a hair card's its head's, the same whichever side shows
    vec3 n = normalize(v_normal);
    if (!gl_FrontFacing && (flags & (MODEL_LEAF | MODEL_HAIR)) == 0) {
        n = -n;
    }

    vec3 t = normalize(v_tangent.xyz);
    t = normalize(t - n * dot(n, t));
    vec3 b = cross(n, t) * v_tangent.w;

#ifdef MODEL_PARALLAX
    g_height = mat.maps1.w;
    vec3 to_eye = u_camera_position.xyz - v_position;
    float near_by = parallax_fade(length(to_eye) * camera_lens(), mat.uv_scale.w * u_parallax_reach.x);
    g_dx = dFdx(uv);
    g_dy = dFdy(uv);
    float held = 0.0;
    float open = 1.0;
    if (near_by > 0.001) {
        g_uv = uv;
        g_lod = parallax_lod(g_dx, g_dy, table_size(g_height));
        g_depth = mat.factors.w * near_by;
        g_middle = fract(mat.uv_scale.z);
        // no material that marches is glass: its row keeps the share of its shadows there
        ParallaxField field = parallax_field(g_depth, g_middle, floor(mat.uv_scale.z), 0.6 * near_by, mat.emissive.a * u_parallax_key.w * near_by);
        // the bitangent goes up the picture, as normal maps have it, and v down
        vec3 down = -b;
        ParallaxHit hit = map_march(field, parallax_view(t, down, n, normalize(to_eye)), parallax_view(t, down, n, u_parallax_key.xyz));
        uv += hit.at;
        held = hit.held;
        open = hit.open;
    }
#endif

    vec3 albedo = mat.base_color.rgb;
    float alpha = 1.0;
    if ((flags & MODEL_MAP_ALBEDO) != 0) {
        vec4 sampled = MAP_SAMPLE(mat.maps0.x, uv);
        albedo = sampled.rgb;
        alpha = sampled.a;
    }

    if ((flags & MODEL_MAP_ALPHA) != 0) {
        alpha = MAP_SAMPLE(mat.maps1.y, uv).r;
    }

    // cut-out: the cutoff is the material's, 0 disables the test
    if (mat.base_color.a > 0.0 && alpha < mat.base_color.a) {
        discard;
    }

    albedo *= v_tint.rgb;
#ifdef SKINNED
    float smooth_by = 1.0;
    float pore = 1.0;
    float lost = 0.0;
    vec3 strand = albedo;
    if ((flags & (MODEL_CLOTH | MODEL_SKIN)) != 0 && (flags & MODEL_MAP_ALBEDO) != 0) {
        vec3 dye = mat.base_color.rgb;
        if ((flags & (MODEL_CLOTH | PEOPLE_MASK)) == (MODEL_CLOTH | PEOPLE_MASK)) {
            dye = cloth_pattern(mat, uv, dye);
        }
        albedo *= dye;
    }
#endif
#ifndef SKINNED
    if (mat.surface.y > 0.0) {
        albedo *= 1.0 + mat.surface.y * surface_breakup(v_surface * mat.surface.z);
    }
#endif

    if ((flags & MODEL_MAP_NORMAL) != 0) {
#ifdef SKINNED
        // a person's map keeps z: how long the mean normal is says how smooth the spot is
        vec4 bump = MAP_SAMPLE(mat.maps0.y, uv);
        vec3 tn = bump.rgb * 2.0 - 1.0;
        smooth_by = length(tn);
        pore = bump.a;
#else
        vec3 tn = tangent_normal(MAP_SAMPLE(mat.maps0.y, uv).rg);
#endif
        n = normalize(mat3(t, b, n) * tn);
    }

#ifdef SKINNED
    if ((flags & (MODEL_CLOTH | PEOPLE_MARKS)) == (MODEL_CLOTH | PEOPLE_MARKS)) {
        n = cloth_folds(mat, uv, v_from_eye, v_push, n);
    }
#endif

    // the close-up layer: rg a tangent-space normal, b cavity around 0.5. Its mips fade it to
    // nothing with distance
    if (mat.detail.y > 0.0) {
        vec4 fine = table_sample(uint(mat.surface.w + 0.5), MODEL_TABLE_SAMPLER, uv * mat.detail.x);
        vec2 tilt = (fine.xy * 2.0 - 1.0) * mat.detail.y;
#ifdef SKINNED
        // alpha is the slope squared, four times: what a mip has evened out of the slope itself is lost
        lost = max(fine.a * 0.25 * mat.detail.y * mat.detail.y - dot(tilt, tilt), 0.0);
#endif
        n = normalize(n + t * tilt.x + b * tilt.y);
        albedo *= mix(1.0, fine.z * 2.0, min(mat.detail.y, 1.0));
#ifndef SKINNED
        if (mat.detail.z > 0.0) {
            vec3 dx = dFdx(v_position);
            vec3 dy = dFdy(v_position);
            float near = 1.0 - smoothstep(GRAIN_FADE.x, GRAIN_FADE.y, length(u_camera_position.xyz - v_position) * camera_lens());
            if (near > 0.0) {
                vec4 grain = surface_grain(uint(mat.surface.w + 0.5), v_position, dx, dy, normalize(v_normal), mat.detail.z, near);
                n = normalize(n + grain.xyz);
                albedo *= grain.a;
            }
        }
#endif
    }

#ifdef SKINNED
    if ((flags & (MODEL_CLOTH | PEOPLE_STITCHES)) == (MODEL_CLOTH | PEOPLE_STITCHES)) {
        cloth_stitches(mat, uv, v_from_eye, n, albedo);
    }
#endif

    float roughness = mat.factors.x;
    if ((flags & MODEL_MAP_ROUGHNESS) != 0) {
        roughness = MAP_SAMPLE(mat.maps0.z, uv).r;
    }

    float metallic = mat.factors.y;
    if ((flags & MODEL_MAP_METALLIC) != 0) {
        metallic = MAP_SAMPLE(mat.maps0.w, uv).r;
    }

    float ao = 1.0;
    if ((flags & MODEL_MAP_AO) != 0) {
        ao = MAP_SAMPLE(mat.maps1.x, uv).r;
    }

#ifndef SKINNED
    if (v_wear != 0u) {
        surface_wear(v_wear, mat.surface.y > 0.0, v_surface, v_normal.y, flags, dFdx(v_position), dFdy(v_position), n, albedo, roughness, ao);
    }
#endif

#ifdef MODEL_PARALLAX
    ao *= open;
    albedo *= parallax_dim(open);
#endif

    vec3 emissive = vec3(0.0);
#ifdef SKINNED
    // people never glow: their row holds colours where other materials name a map
    bool glows = (flags & (MODEL_CLOTH | MODEL_SKIN | MODEL_HAIR | MODEL_EYE)) == 0;
#else
    const bool glows = true;
#endif
    if (glows && dot(mat.emissive.rgb, vec3(1.0)) > 0.0) {
        emissive = mat.emissive.rgb * MAP_SAMPLE(mat.maps1.z, uv).rgb;
    }

#ifdef SKINNED
    if ((flags & (MODEL_SKIN | MODEL_HAIR | MODEL_EYE)) != 0) {
        PersonPixel person;
        float iris = 0.0;
        if ((flags & MODEL_SKIN) != 0) {
            person = people_skin(mat, flags, uv, albedo, n, t, b, smooth_by, pore, lost);
        } else if ((flags & MODEL_HAIR) != 0) {
            person = people_hair(mat, (flags & MODEL_MAP_ALBEDO) != 0 ? strand : vec3(0.16, 0.5, 0.5), n, t, b, v_uv.y);
        } else {
            EyePixel eye = eye_surface(mat, uv, strand, n, t, b, u_camera_position.xyz - v_position);
            vec2 inner = eye_pack(eye.inner);
            person = PersonPixel(eye.albedo, eye.normal, eye.roughness, 0.0, inner.y, inner.x, GBUFFER_ID_EYE);
            iris = eye.iris;
        }

        float lean = 0.0;
        if (person.id == GBUFFER_ID_SKIN || person.id == GBUFFER_ID_EYE) {
            // neither is a metal, so that byte says how much of what is round it the person hides
            vec2 sees = self_shade_skin(v_shade, person.normal, normalize(v_normal));
            if (person.id == GBUFFER_ID_SKIN) {
                // what stands in the way is mostly skin and hair near by, and gives some light back
                // and some wanders in between the strands, as it does onto the strands themselves
                sees.x = mix(0.08, 1.0, sees.x);
                sees.x /= 1.0 - 0.6 * dot(person.albedo, vec3(0.30, 0.59, 0.11)) * (1.0 - sees.x);
            }
            person.metallic = 1.0 - sees.x;
            lean = sees.y;
        } else if (person.id == GBUFFER_ID_HAIR) {
            person.ao = self_shade_hair(self_shade_strands(v_shade, person.normal), person.albedo * person.albedo);
        }
        gbuffer_write(v_position, person.normal, person.albedo, person.metallic, person.roughness, vec3(0.0), person.ao, person.id);
        gbuffer_finish(person.finish);
        gbuffer_lean(person.id == GBUFFER_ID_EYE ? 1.0 - iris : self_shade_pack(lean));
#ifdef VISU_GBUFFER_MOTION
        gbuffer_motion(v_position, v_previous);
#endif
        return;
    }
#endif

#ifdef SKINNED
    // cloth a bent joint folds up is seen where its smooth normal looks away, and the sheen is white
    // there: such a normal comes back to the eye, and what is folded that far in is dark
    {
        vec3 V = normalize(u_camera_position.xyz - v_position);
        float facing = dot(n, V);
        ao *= mix(0.3, 1.0, smoothstep(-0.7, 0.0, facing));
        if (facing < 0.12) {
            n = normalize(n + V * (0.12 - facing));
        }
    }
#endif

    uint kind = (flags & MODEL_LEAF) != 0 ? GBUFFER_ID_FOLIAGE : GBUFFER_ID_OPAQUE;
#ifdef SKINNED
    kind = (flags & MODEL_CLOTH) != 0 ? GBUFFER_ID_CLOTH : kind;
#endif
    gbuffer_write(v_position, n, albedo, metallic, roughness, emissive, ao, kind);
    gbuffer_finish(kind == GBUFFER_ID_FOLIAGE ? leaf_pack(mat.detail.w, v_tint.a) : mat.detail.w);
#ifdef MODEL_PARALLAX
    // where the clouds and the contact shadows lay theirs over it
    gbuffer_out_normal.a = held;
#endif
#ifdef VISU_GBUFFER_MOTION
    gbuffer_motion(v_position, v_previous);
#endif
}
#endif
#endif
