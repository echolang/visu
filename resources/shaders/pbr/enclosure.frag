#version 450

// with the light that bounces inside the buildings, added to the G-buffer's emissive
#pragma visu variant glow VISU_GLOW=1
// and what glossy surfaces reflect: of the room from its picture (visu/room.glsl), of the frame
// from the last one (visu::graphics::ScreenReflections)
#pragma visu variant glow_mirror VISU_GLOW=1 VISU_MIRROR=1

// visu::graphics::EnclosurePass: the frame's occlusion with the share of the outdoor light that
// reaches the pixel beside it. r the screen-space occlusion as it was, g the share for the
// diffuse ambient (toward the normal), b for the specular (toward the reflection). 1 outside
// every enclosure.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;
#ifdef VISU_GLOW
layout(location = 1) out vec4 bounce_color;
#endif

#include "visu/camera.glsl"

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_normal;
layout(set = 1, binding = 2) uniform sampler2D ssao;
#ifdef VISU_GLOW
layout(set = 1, binding = 3) uniform sampler2D gbuffer_albedo;
layout(set = 1, binding = 4) uniform sampler2D gbuffer_material;
layout(set = 1, binding = 5) uniform sampler2D gbuffer_id;
#include "visu/finish.glsl"
#include "visu/gbuffer_id.glsl"
#include "visu/functions/brdf.glsl"
#define VISU_ENCLOSURE_GLOW_SLOT 2
#endif
#ifdef VISU_MIRROR
layout(set = 1, binding = 6) uniform sampler2D u_screen;
#define VISU_ENCLOSURE_ATLAS_SLOT 7
#define VISU_ENCLOSURE_ROOMS_SLOT 3
layout(std140, set = 0, binding = 2) uniform MirrorParams {
    // x 1 when the screen was traced, y 1 when rays went on where it ended (ReflectionRays), zw its size
    vec4 u_mirror;
};
#endif

#define VISU_ENCLOSURE_REACH
#define VISU_ENCLOSURE_VIEWS_SLOT 0
#define VISU_ENCLOSURE_BLOCKS_SLOT 0
#define VISU_ENCLOSURE_SHOWN_SLOT 1
#include "visu/enclosure_light.glsl"

#ifdef VISU_GLOW
#ifdef VISU_MIRROR
vec4 g_found = vec4(0.0);

// what the half resolution trace found for this pixel: of the four texels round it, the ones on
// the same surface
vec4 screen_found(vec3 at, vec3 N)
{
    vec2 p = v_uv * u_mirror.zw - 0.5;
    ivec2 base = ivec2(floor(p));
    vec2 f = p - vec2(base);
    float reach = 0.02 * length(at);
    vec4 sum = vec4(0.0);
    float total = 1e-4;
    for (int i = 0; i < 4; i++) {
        ivec2 o = ivec2(i & 1, i >> 1);
        ivec2 q = clamp(base + o, ivec2(0), ivec2(u_mirror.zw) - 1);
        vec3 there = textureLod(gbuffer_position, (vec2(q) + 0.5) / u_mirror.zw, 0.0).xyz;
        vec2 k = mix(1.0 - f, f, vec2(o));
        float w = k.x * k.y * exp(-abs(dot(there - at, N)) / reach) + 1e-5;
        vec4 found = texelFetch(u_screen, q, 0);
        if (u_mirror.y > 0.5 && g_gloss < 0.2 && found.a > 0.0) {
            // a round jar shows another corner of the room at every turn of its glass
            w *= pow(max(dot(textureLod(gbuffer_normal, (vec2(q) + 0.5) / u_mirror.zw, 0.0).xyz, N), 0.0), 24.0) + 1e-3;
        }
        // weighed by how sure it is, or a miss would darken the hit beside it
        sum += vec4(found.rgb * found.a, found.a) * w;
        total += w;
    }
    return vec4(sum.rgb / max(sum.a, 1e-5), sum.a / total);
}
#endif

// what the surface gives back of the bounced light: diffuse from its normal, and a broad
// highlight from the reflection, which is all a probe a pace apart can tell of a room
vec3 bounce(vec3 N, vec3 V, float ao, float dist)
{
    uint id = gbuffer_id_decode(texture(gbuffer_id, v_uv).r);
    if (id == GBUFFER_ID_UNLIT) {
        return vec3(0.0);
    }
    vec3 albedo = texture(gbuffer_albedo, v_uv).rgb;
    vec4 material = texture(gbuffer_material, v_uv);
    float roughness = clamp(material.r, 0.04, 1.0);
    float NdotV = max(dot(N, V), 0.0);
    // skin says there what it hides from itself, which holds for what the walls throw back too
    float hidden = id == GBUFFER_ID_SKIN || id == GBUFFER_ID_EYE ? material.g : 0.0;
    material.g -= hidden;
    // and an eye which way its iris faces (visu/eye.glsl)
    material.b = id == GBUFFER_ID_EYE ? 1.0 : material.b;
    vec3 F0 = mix(vec3(0.04), albedo, material.g);
    vec3 F = fresnel_schlick_roughness(F0, NdotV, roughness);
    vec3 diffuse = (vec3(1.0) - F) * (1.0 - material.g) * (1.0 - hidden) * albedo * g_glow[0];
    // the split sum's scale and bias without its table (Karis' fit)
    vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
    float a = min(r.x * r.x, exp2(-9.28 * NdotV)) * r.x + r.y;
    vec2 ab = vec2(-1.04, 1.04) * a + r.zw;
    vec3 mirrored = g_glow[1];
#ifdef VISU_MIRROR
    mirrored = mix(mirrored, g_room.rgb, g_room_share * (1.0 - smoothstep(0.55, ROOM_ROUGHEST, roughness)));
    mirrored = mix(mirrored, g_found.rgb, g_found.a);
#endif
    // an eye is a mirror: it sees one way, and most of what the head hides lies elsewhere
    float in_sight = id == GBUFFER_ID_EYE ? sqrt(1.0 - hidden) : 1.0 - hidden;
    vec3 specular = mirrored * (F0 * ab.x + ab.y) * in_sight;
    // the cap every ambient highlight of a rough dielectric has (pbr_dielectric_spec_limit)
    float peak = max(specular.r, max(specular.g, specular.b));
    float cap = max(diffuse.r, max(diffuse.g, diffuse.b));
    float capped = (1.0 - material.g) * roughness * (1.0 - finish_decode(material.a, id).x);
    specular *= mix(1.0, min(1.0, cap / max(peak, 1e-5)), capped);
    if (u_reach.x > 0.0) {
        diffuse *= smoothstep(u_reach.x - u_reach.y, u_reach.x, dist);
    }
#ifdef VISU_MIRROR
    // a ray knows what stands in its way
    float seen = mix(ao, 1.0, g_found.a * u_mirror.y);
    return (diffuse * ao + specular * seen) * material.b * u_count.w;
#else
    return (diffuse + specular) * ao * material.b * u_count.w;
#endif
}
#endif

void main()
{
#ifdef VISU_GLOW
    // added to what is there, weighed by alpha
    bounce_color = vec4(0.0, 0.0, 0.0, 1.0);
#endif
    float ao = texture(ssao, v_uv).r;
    fragment_color = vec4(ao, 1.0, 1.0, 1.0);
    vec4 position = texture(gbuffer_position, v_uv);
    if (position.a < 0.5) {
        return;
    }
    vec3 N = normalize(texture(gbuffer_normal, v_uv).xyz);
    vec3 R = reflect(normalize(position.xyz), N);
    vec3 world = position.xyz + u_camera_position.xyz;
#ifdef VISU_MIRROR
    g_gloss = texture(gbuffer_material, v_uv).r;
#endif
    fragment_color.gb = enclosure_light(world, N, R);
#ifdef VISU_MIRROR
    // the sky's highlight goes with it: all of it where the room or the frame says what is there
    fragment_color.b = mix(fragment_color.b, g_room.a, g_room_share * (1.0 - smoothstep(0.55, ROOM_ROUGHEST, g_gloss)));
    if (u_mirror.x > 0.5 && g_gloss < 0.6) {
        g_found = screen_found(position.xyz, N);
        fragment_color.b *= 1.0 - g_found.a;
    }
#endif
#ifdef VISU_GLOW
    bounce_color.rgb = bounce(N, -normalize(position.xyz), ao, length(position.xyz));
#endif
}
