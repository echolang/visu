/**
 * GBuffer reads for the deferred light pass.
 * 0 position (camera-relative xyz in the attachment; gbuffer.P is world),
 * 1 normal (a: the key light the clouds hold back, cloud_shade.frag), 2 albedo (a: gbuffer_crown), 3 material (roughness, metallic, AO, finish),
 * 4 emissive, 5 id (GBufferId / 255), 6+ environment / IBL, 11 shadow,
 * 12 screen-space AO, with the enclosure's light beside it (enclosure.frag) when a frame has one.
 */
#ifndef VISU_GBUFFER_UNIFORM_GLSL
#define VISU_GBUFFER_UNIFORM_GLSL

#include "visu/camera.glsl"
#include "visu/gbuffer_id.glsl"

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_normal;
layout(set = 1, binding = 2) uniform sampler2D gbuffer_albedo;
layout(set = 1, binding = 3) uniform sampler2D gbuffer_material;
layout(set = 1, binding = 4) uniform sampler2D gbuffer_emissive;
layout(set = 1, binding = 5) uniform sampler2D gbuffer_id;
layout(set = 1, binding = 12) uniform sampler2D gbuffer_ao;

struct GBuffer
{
    vec3 P;
    vec3 relative;
    vec3 N;
    vec3 albedo;
    float metallic;
    float roughness;
    float ao;
    // visu/finish.glsl
    float finish;
    // the share of the key light the clouds let through, 1 without any
    float sunlit;
    // the enclosure's share of diffuse and specular ambient; meaningless unless u_ibl.w is 1
    vec2 openness;
    vec3 emissive;
    // metres of the ball a pictured plant fills, 0 for everything else
    float crown;
    uint id;
    float coverage;
};

// the position texel alone: its alpha is the coverage, so a pass can leave an empty pixel
// before it pays for the other reads
vec4 gbuffer_position_at(vec2 uv)
{
    return texture(gbuffer_position, uv);
}

// every attachment at uv, `position` already read by gbuffer_position_at
GBuffer gbuffer_make(vec2 uv, vec4 position)
{
    vec4 normal = texture(gbuffer_normal, uv);
    vec4 albedo = texture(gbuffer_albedo, uv);
    vec4 material = texture(gbuffer_material, uv);

    GBuffer gbuffer;
    gbuffer.relative = position.rgb;
    gbuffer.P = position.rgb + u_camera_position.xyz;
    gbuffer.N = normal.rgb;
    gbuffer.sunlit = 1.0 - normal.a;
    gbuffer.albedo = albedo.rgb;
    gbuffer.crown = (1.0 - albedo.a) * GBUFFER_CROWN_MOST;
    gbuffer.roughness = material.r;
    gbuffer.metallic = material.g;
    gbuffer.finish = material.a;
    vec3 occlusion = texture(gbuffer_ao, uv).rgb;
    gbuffer.ao = material.b * occlusion.r;
    gbuffer.openness = occlusion.gb;
    gbuffer.emissive = texture(gbuffer_emissive, uv).rgb;
    gbuffer.id = gbuffer_id_decode(texture(gbuffer_id, uv).r);
    gbuffer.coverage = position.a;
    return gbuffer;
}

GBuffer gbuffer_make(vec2 uv)
{
    return gbuffer_make(uv, gbuffer_position_at(uv));
}

#endif

